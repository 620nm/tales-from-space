-- Bounded packaging operations; docs/CHEMISTRY.md and PETROCHEMISTRY.md.
-- Pills split a docked solution into five doses; solid products extract
-- measured, phase-pure batches while leaving liquid carriers behind.
-- Pill timing follows tg chemistry/machinery/chem_master.dm:32,514,552-580.
local dock = require("@lib/dock")
local dock_panel = require("@lib/dock_panel")

local PILLS = 5
local RESIN_PELLET_MOL = 0.1
local PLASTIC_SHEET_MOL = 0.1
local TONER_BATCH_MOL = 0.025
local DREGS_MOL = 1e-9

type ProductRequest = {
    amount: number,
    substance: string,
    definition: string,
    message: string,
    contents: { FillRow }?,
}

type BusyPackager = {
    serial: number,
    expires_tick: number,
}

type PendingFill = {
    vessel_ref: EntityRef,
    machine_ref: EntityRef,
    share: number,
}

local content = {
    id = "chem_packager",
}

if sim ~= nil then
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    dock.attach(
        script_definition,
        dock_panel.opener({
            mode = "slot",
            actions = {
                { key = "package", label = "lunatic/tfs:action.chem_packager.package" },
                {
                    key = "make_resin_pellet",
                    label = "lunatic/tfs:action.chem_packager.make_resin_pellet",
                },
                {
                    key = "mold_plastic_sheet",
                    label = "lunatic/tfs:action.chem_packager.mold_plastic_sheet",
                },
                {
                    key = "make_toner_cartridge",
                    label = "lunatic/tfs:action.chem_packager.make_toner_cartridge",
                },
            },
        })
    )

    local next_package_serial = 0
    local busy_packagers: { [string]: BusyPackager } = {}
    local next_fill_id = 0
    local pending_fills: { [number]: PendingFill } = {}
    local next_transfer_id = 0
    local pending_transfers: { [number]: EntityRef } = {}

    local function reset_state(): ()
        next_package_serial = 0
        busy_packagers = {}
        next_fill_id = 0
        pending_fills = {}
        next_transfer_id = 0
        pending_transfers = {}
    end

    local function is_busy(self: Handle): boolean
        local active = busy_packagers[tostring(self)]
        return active ~= nil and active.expires_tick > sim.tick()
    end

    local function clear_busy(key: string, serial: number): ()
        local entry = busy_packagers[key]
        if entry ~= nil and entry.serial == serial then
            busy_packagers[key] = nil
        end
    end

    -- Everything that is actually IN a vessel, condensed phases only:
    -- what a pill can carry is a liquid or a powder, and a vapor over
    -- it belongs to the beaker.
    local function condensed(obj: Handle): number?
        local read = sim.matter_read(obj)
        if read == nil then
            return nil
        end
        local n = 0
        for _, phases in read.contents do
            n = n + (phases.liquid or 0) + (phases.solid or 0)
        end
        return n
    end

    -- Product buttons only consume the requested solid. Liquid catalyst or
    -- water may remain in the docked vessel, but another solid makes the
    -- batch contaminated and refuses the operation.
    local function pure_solid(read: MatterRead, substance: string, amount: number): boolean
        local wanted = read.contents[substance]
        if wanted == nil or (wanted.solid or 0) + DREGS_MOL < amount then
            return false
        end
        for id, phases in read.contents do
            if id ~= substance and (phases.solid or 0) > DREGS_MOL then
                return false
            end
        end
        return true
    end

    local function product_request(action: string): ProductRequest?
        if action == "make_resin_pellet" then
            return {
                amount = RESIN_PELLET_MOL,
                substance = "polymer_resin",
                definition = "resin_pellet",
                message = "lunatic/tfs:fixtures.chem_packager.the_resin_pellet_drops",
                contents = { { substance = "polymer_resin", mol = RESIN_PELLET_MOL } },
            }
        end
        if action == "mold_plastic_sheet" then
            return {
                amount = PLASTIC_SHEET_MOL,
                substance = "polymer_resin",
                definition = "plastic_sheet",
                message = "lunatic/tfs:fixtures.chem_packager.the_plastic_sheet_drops",
                contents = nil,
            }
        end
        if action == "make_toner_cartridge" then
            return {
                amount = TONER_BATCH_MOL,
                substance = "toner",
                definition = "toner_cartridge",
                message = "lunatic/tfs:fixtures.chem_packager.the_toner_cartridge_drops",
                contents = nil,
            }
        end
        return nil
    end

    local function make_product(
        self: Handle,
        user: Handle,
        vessel: Handle,
        request: ProductRequest
    ): boolean
        if not sim.is_powered(self) then
            sim.message.send({
                recipient = user,
                message = sim.msg(
                    "lunatic/tfs:fixtures.chem_packager.the_packager_is_dark_and",
                    {}
                ),
            })
            return true
        end
        if is_busy(self) then
            sim.message.send({
                recipient = user,
                message = sim.msg("lunatic/tfs:fixtures.chem_packager.busy", {}),
            })
            return true
        end
        local read = sim.matter_read(vessel)
        if read == nil or not pure_solid(read, request.substance, request.amount) then
            sim.message.send({
                recipient = user,
                message = sim.msg(
                    "lunatic/tfs:fixtures.chem_packager.the_batch_is_not_pure_enough",
                    {}
                ),
            })
            return true
        end

        -- Both effects are queued in this one occurrence after the same
        -- reach, power and composition checks. There is no yield that could
        -- leave an extraction without its product or admit a stale source;
        -- a refused extraction mints nothing.
        local tile = self.tile
        if tile == nil then
            return true
        end
        local refused =
            sim.matter.extract({ owner = vessel, amount = request.amount, phases = { "solid" } })
        if refused ~= nil then
            return true
        end
        sim.entity.spawn({
            definition = request.definition,
            at = tile,
            initial = if request.contents ~= nil then { contents = request.contents } else nil,
        })
        sim.message.send({ recipient = user, message = sim.msg(request.message, {}) })
        return true
    end

    local function on_pill_spawn_done(ev: EntitySpawnDonePayload): ()
        local tok = ev.token
        if type(tok) ~= "table" or tok.kind ~= "packager_pill" then
            return
        end
        local fill_id = tok.fill_id
        if type(fill_id) ~= "number" then
            return
        end
        local entry = pending_fills[fill_id]
        pending_fills[fill_id] = nil
        if entry == nil or ev.result ~= "done" or ev.entity == nil or not ev.entity.alive then
            return
        end
        local vessel = sim.resolve(entry.vessel_ref)
        local machine = sim.resolve(entry.machine_ref)
        if
            vessel == nil
            or not vessel.alive
            or machine == nil
            or not machine.alive
            or sim.custody.holder(vessel) ~= machine
            or (condensed(vessel) or 0) < DREGS_MOL
        then
            sim.entity.despawn({ entity = ev.entity })
            return
        end
        next_transfer_id += 1
        local transfer_id = next_transfer_id
        pending_transfers[transfer_id] = ev.entity:ref()
        if
            sim.matter.transfer({
                from = vessel,
                to = ev.entity,
                amount = entry.share,
                overflow = "spill",
                reason = "pour",
                token = transfer_id,
            }) ~= nil
        then
            pending_transfers[transfer_id] = nil
            sim.entity.despawn({ entity = ev.entity })
        end
    end

    local function on_pill_transfer_done(ev: MatterTransferDonePayload): ()
        local transfer_id = ev.token
        if type(transfer_id) ~= "number" then
            return
        end
        local pill_ref = pending_transfers[transfer_id]
        pending_transfers[transfer_id] = nil
        if pill_ref == nil then
            return
        end
        if ev.result ~= "done" or (ev.moved or 0) < DREGS_MOL then
            local pill = sim.resolve(pill_ref)
            if pill ~= nil and pill.alive then
                sim.entity.despawn({ entity = pill })
            end
        end
    end

    local function on_interaction_act(
        ev: InteractionActPayload
    ): boolean | { replaced: boolean }
        if dock_panel.act(ev) == true then
            return true
        end
        local product = product_request(ev.action)
        if product ~= nil then
            local vessel = ev.docked
            if vessel == nil then
                sim.message.send({
                    recipient = ev.actor,
                    message = sim.msg("lunatic/tfs:fixtures.chem_packager.there_is_nothing_in_the", {}),
                })
                return true
            end
            return make_product(ev.subject, ev.actor, vessel, product)
        end
        if ev.action ~= "package" then
            return { replaced = false }
        end
        local self, user, vessel = ev.subject, ev.actor, ev.docked
        if vessel == nil then
            sim.message.send({
                recipient = user,
                message = sim.msg("lunatic/tfs:fixtures.chem_packager.there_is_nothing_in_the", {}),
            })
            return true
        end
        local held = condensed(vessel)
        if held == nil then
            return { replaced = false } -- not something that holds anything
        end
        if not sim.is_powered(self) then
            sim.message.send({
                recipient = user,
                message = sim.msg(
                    "lunatic/tfs:fixtures.chem_packager.the_packager_is_dark_and",
                    {}
                ),
            })
            return true
        end
        if held < 1e-9 then
            sim.message.send({
                recipient = user,
                message = sim.msg("lunatic/tfs:fixtures.chem_packager.there_is_nothing_in_it", {}),
            })
            return true
        end
        local machine_key = tostring(self)
        if is_busy(self) then
            sim.message.send({
                recipient = user,
                message = sim.msg("lunatic/tfs:fixtures.chem_packager.busy", {}),
            })
            return true
        end
        next_package_serial += 1
        local serial = next_package_serial
        busy_packagers[machine_key] = {
            serial = serial,
            expires_tick = sim.tick() + sim.ticks(PILLS * 0.75) + sim.tick_hz(),
        }
        -- tg computes the per-container dose ONCE, off the buffer as it
        -- stood when the print was ordered (chem_master.dm:514).
        local share = held / PILLS
        sim.message.send({
            recipient = user,
            message = sim.msg(
                "lunatic/tfs:fixtures.chem_packager.the_extruder_starts_printing",
                {}
            ),
        })
        sim.spawn_task(user, function(): ()
            local function extruder_stopped(): ()
                clear_busy(machine_key, serial)
                sim.message.send({
                    recipient = user,
                    message = sim.msg(
                        "lunatic/tfs:fixtures.chem_packager.the_extruder_stops",
                        {}
                    ),
                })
            end
            for _ = 1, PILLS do
                if
                    not self.alive
                    or self.tile == nil
                    or not vessel.alive
                    or sim.custody.holder(vessel) ~= self
                    or not sim.is_powered(self)
                    or (condensed(vessel) or 0) < DREGS_MOL
                then
                    extruder_stopped()
                    return
                end
                -- tg's `printing_speed = 0.75 SECONDS` (chem_master.dm:32).
                if sim.do_after(user, 0.75, {}) ~= "ok" then
                    extruder_stopped()
                    return
                end
                if not self.alive then
                    extruder_stopped()
                    return
                end
                if not sim.is_powered(self) then
                    clear_busy(machine_key, serial)
                    sim.message.send({
                        recipient = user,
                        message = sim.msg(
                            "lunatic/tfs:fixtures.chem_packager.the_packager_goes_dark",
                            {}
                        ),
                    })
                    return
                end
                local tile = self.tile
                if
                    tile == nil
                    or not vessel.alive
                    or sim.custody.holder(vessel) ~= self
                    or (condensed(vessel) or 0) < DREGS_MOL
                then
                    extruder_stopped()
                    return
                end
                next_fill_id += 1
                local fill_id = next_fill_id
                pending_fills[fill_id] = {
                    vessel_ref = vessel:ref(),
                    machine_ref = self:ref(),
                    share = share,
                }
                local spawn_err = sim.entity.spawn({
                    definition = "pill",
                    at = tile,
                    token = { kind = "packager_pill", fill_id = fill_id },
                })
                if spawn_err ~= nil then
                    pending_fills[fill_id] = nil
                    extruder_stopped()
                    return
                end
            end
            clear_busy(machine_key, serial)
            local done_tile = self.tile
            if done_tile ~= nil then
                sim.sound.play({ sound = "vend", at = done_tile })
            end
            sim.message.send({
                recipient = user,
                message = sim.msg(
                    "lunatic/tfs:fixtures.chem_packager.the_extruder_clicks_and_stops",
                    {}
                ),
            })
        end)
        return true
    end

    sim.handle("round.bootstrap", { kind = "react" }, reset_state)
    script_definition:handle("entity.spawn.done", { kind = "react", issued_by_me = true }, on_pill_spawn_done)
    script_definition:handle("matter.transfer.done", { kind = "react", issued_by_me = true }, on_pill_transfer_done)
    script_definition:handle("interaction.act", { kind = "replace", route = "act" }, on_interaction_act)
end

return content
