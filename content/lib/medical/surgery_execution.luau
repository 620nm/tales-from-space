-- Operation timing, failure rolls, looping execution, sounds, messages,
-- and world effects for surgery (`DOAFTER_SOURCE_SURGERY`).
local bloodshed = require("@lib/bloodshed")
local preserved_organ = require("@lib/medical/preserved_organ")
local catalog = require("@lib/medical/surgery_catalog")
local tools = require("@lib/medical/surgery_tools")
local types = require("@lib/medical/surgery_types")
local research_awards = require("@lib/research/awards")

local execution = {}

local FAILURE_THRESHOLD = 2.5
local FAILURE_PER_SECOND = 10
local MAX_EFFECT_CHUNK = 40.0
local MAX_REVIVE_BRUTE = 180
local MAX_REVIVE_BURN = 180
local REVIVE_BLOOD_FLOOR = 2.8
local REVIVE_OXY_HEAL = 50
local REVIVE_BRAIN_OK_DAMAGE = 15
local REVIVE_BRAIN_OK_CAP = 180
local REVIVE_BRAIN_FAIL_DAMAGE = 50
local REVIVE_BRAIN_FAIL_CAP = 199
local ATTACH_REJECTION_TOX = 10

type BusyEntry = {
    serial: number,
    expires_tick: number,
}

local next_serial = 0
local busy_surgeons: { [string]: BusyEntry } = {}

function execution.reset(): ()
    next_serial = 0
    busy_surgeons = {}
end

function execution.is_busy(surgeon: Handle): boolean
    local entry = busy_surgeons[tostring(surgeon)]
    return entry ~= nil and entry.expires_tick > sim.tick()
end

function execution.claim_busy(actor: Handle, duration_s: number): number
    next_serial += 1
    local serial = next_serial
    busy_surgeons[tostring(actor)] = {
        serial = serial,
        expires_tick = sim.tick() + sim.ticks(duration_s) + sim.tick_hz(),
    }
    return serial
end

function execution.release_busy(actor: Handle, serial: number): ()
    local actor_key = tostring(actor)
    local active = busy_surgeons[actor_key]
    if active ~= nil and active.serial == serial then
        busy_surgeons[actor_key] = nil
    end
end

local function op_msg_key(op_id: string, kind: "preop" | "success" | "failure"): string
    return "lunatic/tfs:lib.surgery.op." .. op_id .. "." .. kind
end

local function play_sound(sound: string?, at: TileAddress?): ()
    if sound ~= nil and at ~= nil then
        sim.sound.play({ sound = sound, at = at })
    end
end

local function send_msg(
    recipient: Handle,
    key: string,
    params: { [string]: Quantity | boolean | number | string }
): ()
    sim.message.send({ recipient = recipient, message = sim.msg(key, params) })
end

local function preop_sound_for(op: types.Operation, implement: Handle?): string?
    if op.preop_sound_by_tool ~= nil and implement ~= nil then
        local props = tools.props(implement.prototype)
        local tool = if props ~= nil then props.tool else nil
        if tool ~= nil and op.preop_sound_by_tool[tool] ~= nil then
            return op.preop_sound_by_tool[tool]
        end
    end
    return op.preop_sound
end

local function should_skip_damage(op: types.Operation, implement: Handle?): boolean
    if op.no_damage_tools == nil or implement == nil then
        return false
    end
    local props = tools.props(implement.prototype)
    local tool = if props ~= nil then props.tool else nil
    return tool ~= nil and catalog.list_has(op.no_damage_tools, tool)
end

local function round_tenth(value: number): number
    return ((value * 10 + 0.5) // 1) / 10
end

local function compute_timing(op: types.Operation, patient: Handle, tool_mult: number): (number, number)
    local loc = if op.self_only then 1.0 else tools.location_mod(patient)
    local raw_m = tool_mult * loc
    local rounded_m = ((raw_m * 100 + 0.5) // 1) / 100
    local m = if rounded_m > 0.01 then rounded_m else 0.01
    local real_secs = op.time * (if m < FAILURE_THRESHOLD then m else FAILURE_THRESHOLD)
    local failure_pct = 0
    if m > FAILURE_THRESHOLD then
        failure_pct = math.clamp(
            (FAILURE_PER_SECOND * op.time * (m - FAILURE_THRESHOLD) + 0.5) // 1,
            0,
            99
        )
    end
    return real_secs, failure_pct
end

local function apply_chunked_damage(target: Handle, part: string, amounts: { [string]: number }): ()
    for pool, total in amounts do
        local left = total
        while left > 1e-6 do
            local chunk = if left < MAX_EFFECT_CHUNK then left else MAX_EFFECT_CHUNK
            bloodshed.suppress_for(target)
            sim.damage.apply({ target = target, part = part, amounts = { [pool] = chunk } })
            left -= chunk
            if left > 1e-6 then
                sim.sleep(1 / sim.tick_hz())
                if target.alive ~= true then
                    return
                end
            end
        end
    end
end

local function apply_chunked_heal(
    target: Handle,
    part: string?,
    amounts: { [string]: number }
): ()
    for pool, total in amounts do
        local left = total
        while left > 1e-6 do
            local chunk = if left < MAX_EFFECT_CHUNK then left else MAX_EFFECT_CHUNK
            if part ~= nil then
                sim.healing.apply({ target = target, part = part, amounts = { [pool] = chunk } })
            else
                sim.healing.apply({ target = target, amounts = { [pool] = chunk } })
            end
            left -= chunk
            if left > 1e-6 then
                sim.sleep(1 / sim.tick_hz())
                if target.alive ~= true then
                    return
                end
            end
        end
    end
end

local function apply_chunked_organ(
    host: Handle,
    socket_id: string,
    total: number,
    mend: boolean
): ()
    local left = total
    while left > 1e-6 do
        local chunk = if left < MAX_EFFECT_CHUNK then left else MAX_EFFECT_CHUNK
        if mend then
            sim.component.mend({ host = host, selector = socket_id, amount = chunk })
        else
            sim.component.wear({ host = host, selector = socket_id, amount = chunk })
        end
        left -= chunk
    end
end

local function apply_brain_cap_damage(
    patient: Handle,
    brain_sock: SocketRead,
    amount: number,
    cap: number
): ()
    local damage = brain_sock.damage
    local max = brain_sock.max
    if damage == nil or max == nil then
        return
    end
    local ceiling = if cap < max then cap else max
    local room = ceiling - damage
    if room > 0 then
        apply_chunked_organ(patient, "brain", if amount < room then amount else room, false)
    end
end

local function check_revival_viable(
    op: types.Operation,
    body: BodyRead,
    sockets: { [string]: SocketRead }?
): boolean
    if sockets == nil then
        return false
    end
    local brute = body.pools.brute or 0
    local burn = body.pools.burn or 0
    if brute >= MAX_REVIVE_BRUTE or burn >= MAX_REVIVE_BURN then
        return false
    end
    if body.fluid ~= nil and body.fluid <= REVIVE_BLOOD_FLOOR then
        return false
    end
    local brain_sock = sockets.brain
    if brain_sock == nil or brain_sock.seated == false then
        return false
    end
    local brain = sim.organ(brain_sock.seated)
    if brain == nil or brain.failing then
        return false
    end
    local is_robotic = catalog.list_has(brain.tags, "robotic")
    if (op.revival == "mechanic") ~= is_robotic then
        return false
    end
    local heart_sock = sockets.heart
    if heart_sock ~= nil then
        if heart_sock.seated == false then
            return false
        end
        local heart = sim.organ(heart_sock.seated)
        if heart == nil or heart.failing then
            return false
        end
    end
    return true
end

local function handle_failure(
    surgeon: Handle,
    patient: Handle,
    zone: string,
    zone_label: string,
    op: types.Operation,
    body: BodyRead,
    socket_id: string?,
    sock: SocketRead?
): ()
    play_sound(op.failure_sound, patient.tile)
    local p_name = patient.name or ""
    if op.tend ~= nil then
        local loss = body.pools[op.tend] or 0
        local deal = (op.tend_flat or 0) * 0.8 + round_tenth(loss * (op.tend_mult or 0) * 0.5)
        if deal > 0 then
            apply_chunked_damage(patient, zone, { [op.tend] = deal })
        end
        send_msg(surgeon, op_msg_key(op.id, "failure"), {
            patient = p_name,
            zone = zone_label,
        })
        return
    end
    if op.organ == "repair" and socket_id ~= nil and sock ~= nil and sock.max ~= nil then
        if op.organ_fail_brain_damage ~= nil then
            local sockets = sim.sockets(patient)
            local brain_sock = if sockets ~= nil then sockets.brain else nil
            if brain_sock ~= nil and brain_sock.seated ~= false then
                apply_brain_cap_damage(
                    patient,
                    brain_sock,
                    op.organ_fail_brain_damage,
                    brain_sock.max or 200
                )
                send_msg(surgeon, "lunatic/tfs:lib.surgery.msg.failure_head_stab", { patient = p_name })
                return
            end
            send_msg(surgeon, op_msg_key(op.id, "failure"), {
                patient = p_name,
                zone = zone_label,
            })
            return
        end
        if op.organ_fail_fraction ~= nil then
            apply_chunked_organ(patient, socket_id, sock.max * op.organ_fail_fraction, false)
        end
        if op.organ_fail_bleed_stacks ~= nil then
            sim.body.leak({
                entity = patient,
                zone = zone,
                reservoir = "blood",
                stacks = op.organ_fail_bleed_stacks,
            })
            send_msg(surgeon, "lunatic/tfs:lib.surgery.msg.failure_bypass", { patient = p_name })
            return
        end
    end
    send_msg(
        surgeon,
        op_msg_key(op.id, "failure"),
        if op.self_only then { zone = zone_label } else { patient = p_name, zone = zone_label }
    )
end

local function award_surgery_step(
    surgeon: Handle,
    patient: Handle,
    op_id: string,
    fallback_site: TileAddress?
): ()
    local site = (if patient.alive then patient.tile else nil)
        or (if surgeon.alive then surgeon.tile else nil)
        or fallback_site
    research_awards.grant("med_surgery_step", {
        actor = surgeon,
        site = site,
        target_key = tostring(patient) .. ":" .. op_id,
    })
end

local function apply_success(
    surgeon: Handle,
    patient: Handle,
    zone: string,
    zone_label: string,
    implement: Handle?,
    candidate: types.Candidate,
    body: BodyRead,
    part: PartRead,
    sockets: { [string]: SocketRead }?
): boolean
    local op = candidate.op
    local p_name = patient.name or ""
    local initial_site = patient.tile or surgeon.tile
    play_sound(op.success_sound, initial_site)
    if op.tend ~= nil then
        -- tg asks about the chest whatever zone is aimed at (`operation_healing.dm:192`).
        local covered = tools.is_covered(patient, "chest")
        local dead_mult = if not body.animate then 0.2 else 1.0
        local cover_mult = if covered then 0.55 else 1.0
        local loss = body.pools[op.tend] or 0
        local heal = (op.tend_flat or 0) + round_tenth(loss * (op.tend_mult or 0) * dead_mult * cover_mult)
        if heal > 0 then
            apply_chunked_heal(patient, nil, { [op.tend] = heal })
        end
        if covered then
            send_msg(surgeon, "lunatic/tfs:lib.surgery.msg.tend_covered_note", { patient = p_name })
        else
            send_msg(surgeon, op_msg_key(op.id, "success"), {
                patient = p_name,
                zone = zone_label,
            })
        end
        if heal > 0 and patient.alive then
            award_surgery_step(surgeon, patient, op.id, initial_site)
        end
        return (loss - heal) > 1e-6
    end
    if op.sets ~= nil or op.clears ~= nil then
        sim.part.set_flags({ body = patient, part = zone, set = op.sets, clear = op.clears })
    end
    if op.damage ~= nil and not should_skip_damage(op, implement) then
        apply_chunked_damage(patient, zone, op.damage)
    end
    local should_heal = op.heal ~= nil and (op.heal_if == nil or part.flags[op.heal_if] == true)
    if should_heal and op.heal ~= nil then
        apply_chunked_heal(patient, zone, op.heal)
    end
    local socket_id = candidate.socket
    local sock = if socket_id ~= nil and sockets ~= nil then sockets[socket_id] else nil
    if op.organ == "remove" and sock ~= nil and sock.seated ~= false then
        local landing = patient.tile
        if landing ~= nil then
            sim.entity.transfer({ entity = sock.seated, to = landing, reason = "surgery_remove" })
        end
    elseif op.organ == "insert" and socket_id ~= nil and implement ~= nil then
        sim.entity.transfer({
            entity = implement,
            to = { holder = patient, seat = socket_id },
            reason = "surgery_insert",
            token = { kind = "surgery_insert" },
        })
    elseif op.organ == "repair" and socket_id ~= nil and sock ~= nil and sock.damage ~= nil and sock.max ~= nil then
        local mended = 0
        if op.organ_heal_delta ~= nil then
            local delta = sock.max * op.organ_heal_delta
            mended = if sock.damage < delta then sock.damage else delta
        elseif op.organ_heal_to ~= nil then
            local target_dmg = sock.max * op.organ_heal_to
            if sock.damage > target_dmg then
                mended = sock.damage - target_dmg
            end
        end
        if mended > 0 then
            apply_chunked_organ(patient, socket_id, mended, true)
        end
        if not op.organ_repeatable then
            sim.component.set_condition({
                host = patient,
                selector = socket_id,
                condition = preserved_organ.operated_on,
                held = true,
            })
        end
        send_msg(surgeon, op_msg_key(op.id, "success"), {
            organ = candidate.organ_name or socket_id,
            patient = p_name,
        })
        if mended > 0 then
            award_surgery_step(surgeon, patient, op.id, initial_site)
        end
        return op.looping == true and (sock.damage - mended) > 1e-6
    elseif op.limb == "amputate" then
        local item = part.item
        local landing = patient.tile
        if item ~= nil and landing ~= nil and not catalog.part_has_seated_organs(part) then
            sim.part.set_flags({ body = patient, part = zone, clear = types.ALL_SURGERY_FLAGS })
            sim.entity.transfer({ entity = item, to = landing, reason = "surgery_amputate" })
        end
    elseif op.limb == "attach" and implement ~= nil then
        local limb_spec = tools.limb_spec(implement.prototype)
        sim.entity.transfer({
            entity = implement,
            to = { holder = patient, seat = zone },
            reason = "surgery_attach",
            token = {
                kind = "surgery_attach",
                organic = limb_spec ~= nil and not limb_spec.robotic,
            },
        })
    elseif op.revival ~= nil then
        local oxy = body.pools.oxy or 0
        local healed_oxy = if oxy > 0
            then (if oxy < REVIVE_OXY_HEAL then oxy else REVIVE_OXY_HEAL)
            else 0
        -- Completion validated these sockets. Healing below can yield.
        if op.sets ~= nil or op.clears ~= nil or op.damage ~= nil or should_heal then
            sockets = sim.sockets(patient)
        end
        local viable = (body.health + healed_oxy) > -body.max_health
            and check_revival_viable(op, body, sockets)
        if healed_oxy > 0 then
            apply_chunked_heal(patient, nil, { oxy = healed_oxy })
            if patient.alive ~= true then
                return false
            end
            sockets = sim.sockets(patient)
        end
        local brain_sock = if sockets ~= nil then sockets.brain else nil
        if viable then
            if body.properties.deceased ~= nil then
                sim.body.set_property({ entity = patient, property = "deceased", value = 0 })
            end
            local heart_sock = if sockets ~= nil then sockets.heart else nil
            if heart_sock ~= nil and heart_sock.seated ~= false then
                sim.component.set_condition({
                    host = patient,
                    selector = "heart",
                    condition = "arrested",
                    held = false,
                })
            end
            if brain_sock ~= nil then
                apply_brain_cap_damage(patient, brain_sock, REVIVE_BRAIN_OK_DAMAGE, REVIVE_BRAIN_OK_CAP)
            end
            send_msg(surgeon, "lunatic/tfs:lib.surgery.msg.revival_success", { patient = p_name })
            award_surgery_step(surgeon, patient, op.id, initial_site)
        else
            if brain_sock ~= nil then
                apply_brain_cap_damage(patient, brain_sock, REVIVE_BRAIN_FAIL_DAMAGE, REVIVE_BRAIN_FAIL_CAP)
            end
            send_msg(surgeon, "lunatic/tfs:lib.surgery.msg.revival_failed", { patient = p_name })
        end
        return false
    end
    send_msg(
        surgeon,
        op_msg_key(op.id, "success"),
        if op.self_only then { zone = zone_label } else { patient = p_name, zone = zone_label }
    )
    award_surgery_step(surgeon, patient, op.id, initial_site)
    return false
end

function execution.on_transfer_done(ev: EntityTransferDonePayload): ()
    if ev.result ~= "done" or type(ev.token) ~= "table" then
        return
    end
    local holder = ev.holder
    local seat = ev.seat
    if holder == nil or holder.alive ~= true or seat == nil then
        return
    end
    local kind = ev.token.kind
    if kind == "surgery_attach" then
        sim.part.set_flags({ body = holder, part = seat, clear = types.ALL_SURGERY_FLAGS })
        if ev.token.organic == true then
            apply_chunked_damage(holder, seat, { tox = ATTACH_REJECTION_TOX })
        end
    elseif kind == "surgery_insert" then
        preserved_organ.clear_all(ev.entity)
    end
end

local function revalidate(
    surgeon: Handle,
    patient: Handle,
    zone: string,
    implement: Handle?,
    candidate: types.Candidate
): (BodyRead?, PartRead?, { [string]: SocketRead }?)
    local op = candidate.op
    if surgeon.alive ~= true or patient.alive ~= true then
        return nil, nil, nil
    end
    if implement ~= nil and implement.alive ~= true then
        return nil, nil, nil
    end
    if tools.active_held(surgeon) ~= implement or tools.implement_mult(op, implement) == nil then
        return nil, nil, nil
    end
    local body = sim.body.read(patient)
    if body == nil then
        return nil, nil, nil
    end
    if op.lying ~= false and body.posture ~= "lying" then
        return nil, nil, nil
    end
    if op.dead_only and body.animate then
        return nil, nil, nil
    end
    if not op.ignore_clothes and tools.is_covered(patient, zone) then
        return nil, nil, nil
    end
    local parts = sim.parts(patient)
    local part = if parts ~= nil then parts[zone] else nil
    if part == nil or not catalog.part_matches(op, part, zone) then
        return nil, nil, nil
    end
    if op.tend ~= nil and (body.pools[op.tend] or 0) <= 0 then
        return nil, nil, nil
    end
    if op.limb == "amputate" and (part.item == nil or catalog.part_has_seated_organs(part)) then
        return nil, nil, nil
    end
    if op.limb == "attach" then
        local spec = tools.limb_spec(if implement ~= nil then implement.prototype else nil)
        if spec == nil or spec.zone ~= zone then
            return nil, nil, nil
        end
    end
    local socket_id = candidate.socket
    local needs_sockets = op.revival ~= nil or (op.organ ~= nil and socket_id ~= nil)
    local sockets = if needs_sockets then sim.sockets(patient) else nil
    if op.revival ~= nil and not catalog.revival_eligible(op, sockets) then
        return nil, nil, nil
    end
    if op.organ == nil then
        return body, part, sockets
    end
    if socket_id == nil then
        return nil, nil, nil
    end
    local sock = if sockets ~= nil then sockets[socket_id] else nil
    if sock == nil or sock.zone ~= zone or not catalog.socket_flags_ok(sock, part.flags) then
        return nil, nil, nil
    end
    if op.organ == "insert" then
        local held_organ = if implement ~= nil then sim.organ(implement) else nil
        if sock.seated ~= false or held_organ == nil or held_organ.slot ~= socket_id then
            return nil, nil, nil
        end
    elseif op.organ == "remove" then
        if sock.seated == false then
            return nil, nil, nil
        end
    elseif op.organ == "repair" then
        if not catalog.repair_eligible(op, sock) then
            return nil, nil, nil
        end
    end
    return body, part, sockets
end

function execution.start(
    surgeon: Handle,
    patient: Handle,
    zone: string,
    implement: Handle?,
    candidate: types.Candidate
): ()
    local op = candidate.op
    local init_secs = compute_timing(op, patient, candidate.tool_mult)
    local surgeon_key = tostring(surgeon)
    local serial = execution.claim_busy(surgeon, init_secs)

    sim.spawn_task(surgeon, function()
        while true do
            local real_secs, failure_pct = compute_timing(op, patient, candidate.tool_mult)
            local pre_body = sim.body.read(patient)
            local pre_parts = sim.parts(patient)
            local pre_part = if pre_parts ~= nil then pre_parts[zone] else nil
            local zone_label = if pre_part ~= nil then pre_part.label else zone
            local p_name = patient.name or ""
            play_sound(preop_sound_for(op, implement), patient.tile)
            local socket_id = candidate.socket
            if op.organ == "repair" and socket_id ~= nil then
                send_msg(surgeon, op_msg_key(op.id, "preop"), {
                    organ = candidate.organ_name or socket_id,
                    patient = p_name,
                })
            elseif op.self_only then
                send_msg(surgeon, op_msg_key(op.id, "preop"), { zone = zone_label })
            else
                send_msg(surgeon, op_msg_key(op.id, "preop"), {
                    patient = p_name,
                    zone = zone_label,
                })
            end
            local pain_key = op.pain_key
            if patient ~= surgeon and pre_body ~= nil and pre_body.animate and pain_key ~= nil then
                send_msg(patient, pain_key, { zone = zone_label })
            end
            busy_surgeons[surgeon_key] = {
                serial = serial,
                expires_tick = sim.tick() + sim.ticks(real_secs) + sim.tick_hz(),
            }
            local outcome = sim.do_after(surgeon, real_secs, {
                subject = patient,
                stationary = true,
                subject_stationary = true,
                subject_posture = if op.lying ~= false then "lying" else nil,
            })
            if outcome ~= "ok" then
                break
            end
            local body, part, sockets = revalidate(surgeon, patient, zone, implement, candidate)
            if body == nil or part == nil then
                break
            end
            if failure_pct > 0 and (sim.random("surgery") * 100) // 1 < failure_pct then
                local failed_id = candidate.socket
                local sock = if failed_id ~= nil and sockets ~= nil then sockets[failed_id] else nil
                handle_failure(surgeon, patient, zone, part.label, op, body, failed_id, sock)
                -- A slip does not end a looping operation (`_operation.dm` `try_perform`).
                if not op.looping or revalidate(surgeon, patient, zone, implement, candidate) == nil then
                    break
                end
                continue
            end
            local keep_going = apply_success(
                surgeon,
                patient,
                zone,
                part.label,
                implement,
                candidate,
                body,
                part,
                sockets
            )
            if not op.looping or not keep_going then
                break
            end
        end
        execution.release_busy(surgeon, serial)
    end)
end

return execution
