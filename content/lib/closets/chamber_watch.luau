-- What a shut cadaver chamber does about its contents, one pass a second from
-- its close until it opens or goes: the lamp (`morgue.dm:391-410`), the alarm
-- (`:241,281-283`), cooling contained bodies toward -60 C at 4 K/s
-- (`:245-248,294-298`, rejecting extracted heat into the room's air), and the
-- corpses' held organs (`preserved` condition). The chamber runs on its cord,
-- so power loss drops all four. The program in its `chamber` slot chooses the
-- lamp and the alarm (`reference/scripts/cadaver_chamber.luau`); how often the
-- alarm sounds, cooling, what is preserved and the rule below are not its to
-- change.
--
-- A lamp is a scripted state, and the engine treats only the exact `closed`
-- state as holding an occupant: resist, room air, speech and the occupant's
-- view all stop in any other. So a chamber holding anyone animate stays
-- `closed`, and no lamp shows for them.

local body_heat = require("@lib/medical/body_heat")
local data = require("@lib/closets/data")
local guest_plan = require("@lib/guest_plan")
local preserved_organ = require("@lib/medical/preserved_organ")
local program_advice = require("@lib/program_advice")

local chamber_watch = {}
chamber_watch.WATCH_TIMER = "lunatic/tfs:cadaver_chamber_watch"
chamber_watch.PRUNE_TIMER = "lunatic/tfs:cadaver_chamber_prune"
chamber_watch.SLOT = "chamber"
chamber_watch.FAULT = "lunatic/tfs:chamber_program_faulted"

local ALERT_SOUND = "cadaver_alert"
-- tg's once a minute (`morgue.dm:241,281-283`).
local ALARM_SECONDS = 60.0
local PASS_SECONDS = 1.0
local PRUNE_SECONDS = 5.0
-- tg's cooling target and rate (`morgue.dm:245-248,294-298`).
local COOL_TARGET_K = 273.15 - 60.0
local COOL_RATE_K_PER_S = 4.0
local MOLAR_EPSILON = 1e-12

type ChamberAnswer = { lamp: string, alert: boolean }

type CooledBody = { entity: Handle, core_k: number }

type ChamberWatch = {
	key: string,
	chamber: Handle,
	-- The organic organs whose preservation this watch holds.
	held: { Handle },
	-- Survives the door, as tg's `next_beep` does: a cycled door beeps no faster.
	next_alarm_tick: number,
	-- What the program last said of the contents.
	advice: program_advice.Advice<ChamberAnswer>?,
}

type ChamberContents = {
	items: boolean,
	living: boolean,
	dead_count: number,
	organs: { Handle },
	bodies: { CooledBody },
}

local ANSWER_FIELDS: { [string]: boolean } = { lamp = true, alert = true }
table.freeze(ANSWER_FIELDS)
-- The lamps a program may name, by the state that draws each.
local LAMPS: { [string]: string } = {
	none = data.closed_state,
	items = data.chamber_items_state,
	bodies = data.chamber_bodies_state,
}
table.freeze(LAMPS)

local watches: { [string]: ChamberWatch } = {}

local function has_watches(): boolean
	for _ in watches do
		return true
	end
	return false
end

local function read_contents(chamber: Handle): ChamberContents
	local reading: ChamberContents = {
		items = false,
		living = false,
		dead_count = 0,
		organs = {},
		bodies = {},
	}
	for _, held in chamber.contents or {} do
		local body = sim.body.read(held)
		if body == nil then
			reading.items = true
		else
			local core_k = body.properties.core_temperature_k
			if core_k ~= nil then
				reading.bodies[#reading.bodies + 1] = { entity = held, core_k = core_k }
			end
			if body.animate == true then
				reading.living = true
			else
				reading.dead_count += 1
				preserved_organ.collect_corpse_organs(held, reading.organs)
			end
		end
	end
	return reading
end

-- Cools contained bodies toward COOL_TARGET_K at COOL_RATE_K_PER_S and rejects
-- the extracted heat into the room's air when air is present.
local function cool_bodies(chamber: Handle, bodies: { CooledBody }): ()
	local max_drop = COOL_RATE_K_PER_S * PASS_SECONDS
	local removed_j = 0
	for _, entry in bodies do
		if entry.core_k > COOL_TARGET_K then
			local drop = entry.core_k - COOL_TARGET_K
			if drop > max_drop then
				drop = max_drop
			end
			sim.body.set_temperature({
				body = entry.entity,
				kelvin = entry.core_k - drop,
			})
			removed_j += drop * body_heat.CAPACITY_J_PER_K
		end
	end
	if removed_j > 0 then
		local at = chamber.tile
		if at ~= nil then
			local room = sim.matter_read(at.matter)
			if room ~= nil and room.moles > MOLAR_EPSILON then
				sim.matter.add_energy({ owner = at.matter, joules = removed_j })
			end
		end
	end
end

-- The stock answer, for a chamber whose program gave none.
local function stock_answer(reading: ChamberContents): ChamberAnswer
	local lamp = if reading.dead_count > 0 then "bodies" elseif reading.items then "items" else "none"
	return { lamp = lamp, alert = reading.living }
end

local function check_answer(value: unknown): ChamberAnswer?
	if not guest_plan.fields(value, ANSWER_FIELDS) then
		return nil
	end
	local answer = value :: { [string]: unknown }
	local lamp, alert = answer.lamp, answer.alert
	if type(lamp) ~= "string" or LAMPS[lamp] == nil or type(alert) ~= "boolean" then
		return nil
	end
	return { lamp = lamp, alert = alert }
end

local function answer_for(watch: ChamberWatch, reading: ChamberContents): ChamberAnswer
	local advice = program_advice.ask(watch.advice, {
		machine = watch.chamber,
		slot = chamber_watch.SLOT,
		name = "contents",
		reading = { items = reading.items, living = reading.living, dead = reading.dead_count },
		check = check_answer,
		fault_field = chamber_watch.FAULT,
	})
	watch.advice = advice
	return advice.answer or stock_answer(reading)
end

-- Dark for anyone animate and dark for nothing at all, whatever the program
-- says, so a dark chamber never tells the two apart.
local function lamp_state(answer: ChamberAnswer, reading: ChamberContents): string
	if reading.living or not (reading.items or reading.dead_count > 0) then
		return data.closed_state
	end
	return LAMPS[answer.lamp]
end

local function forget(watch: ChamberWatch): ()
	if watches[watch.key] == watch then
		watches[watch.key] = nil
	end
end

-- One look at the chamber. False ends the watch: nothing held survives a
-- chamber that opened or was destroyed, and an empty one has nothing to watch.
-- Only destruction forgets the record, which carries the alarm's cooldown.
local function pass(watch: ChamberWatch): boolean
	local chamber = watch.chamber
	if chamber.alive ~= true then
		preserved_organ.reconcile(watch.key, watch.held, {})
		forget(watch)
		return false
	end
	if chamber.state == data.open_state then
		preserved_organ.reconcile(watch.key, watch.held, {})
		return false
	end
	local reading = read_contents(chamber)
	local powered = sim.is_powered(chamber)
	local wanted: { Handle } = if powered then reading.organs else {}
	preserved_organ.reconcile(watch.key, watch.held, wanted)
	local lamp, alert = data.closed_state, false
	if powered then
		cool_bodies(chamber, reading.bodies)
		local answer = answer_for(watch, reading)
		lamp, alert = lamp_state(answer, reading), answer.alert
	end
	if chamber.state ~= lamp then
		sim.appearance.set_state({ entity = chamber, state = lamp })
	end
	local at = chamber.tile
	if alert and at ~= nil and sim.tick() >= watch.next_alarm_tick then
		sim.sound.play({ sound = ALERT_SOUND, at = at })
		watch.next_alarm_tick = sim.tick() + sim.ticks(ALARM_SECONDS)
	end
	return reading.items or reading.living or reading.dead_count > 0
end

local function watch_of(chamber: Handle): ChamberWatch
	local key = tostring(chamber)
	local existing = watches[key]
	if existing ~= nil then
		return existing
	end
	local watch: ChamberWatch = {
		key = key,
		chamber = chamber,
		held = {},
		next_alarm_tick = 0,
	}
	watches[key] = watch
	return watch
end

local function schedule_prune(): ()
	if not has_watches() then
		return
	end
	if sim.timer.remaining({ scope = "round", id = chamber_watch.PRUNE_TIMER }) == nil then
		sim.timer.schedule({
			id = chamber_watch.PRUNE_TIMER,
			scope = "round",
			delay_seconds = PRUNE_SECONDS,
		})
	end
end

-- An empty, open or dark chamber asks its program nothing, so one that was no use
-- and has since been changed is let off here: the new one has not failed yet.
local function drop_old_fault(watch: ChamberWatch): ()
	local advice = watch.advice
	if advice == nil or advice.answer ~= nil then
		return
	end
	local chamber = watch.chamber
	if advice.program == sim.disl.slot_program(chamber, chamber_watch.SLOT) then
		return
	end
	watch.advice = nil
	if sim.field.get(chamber, chamber_watch.FAULT) == true then
		sim.field.clear({ entity = chamber, key = chamber_watch.FAULT })
	end
end

local function prune_dead(): ()
	local dead: { string } = {}
	for key, watch in watches do
		if watch.chamber.alive ~= true then
			dead[#dead + 1] = key
		else
			drop_old_fault(watch)
		end
	end
	table.sort(dead)
	for _, key in dead do
		local watch = watches[key]
		if watch ~= nil then
			preserved_organ.reconcile(watch.key, watch.held, {})
			forget(watch)
		end
	end
	if has_watches() then
		sim.timer.schedule({
			id = chamber_watch.PRUNE_TIMER,
			scope = "round",
			delay_seconds = PRUNE_SECONDS,
		})
	end
end

-- Release preservation immediately on open while retaining the watch entry so
-- `next_alarm_tick` survives door cycles.
function chamber_watch.on_open_done(ev: ContainerOpenDonePayload): ()
	local chamber = ev.subject
	if ev.result ~= "done" or chamber == nil then
		return
	end
	local watch = watches[tostring(chamber)]
	if watch ~= nil then
		preserved_organ.reconcile(watch.key, watch.held, {})
	end
	sim.timer.cancel({ scope = chamber, id = chamber_watch.WATCH_TIMER })
end

-- Entity-scoped timer on the chamber (so `sound.play` inherits the chamber's
-- live anchor tile): first pass lands one tick after close or stock spawn
-- (once buffered close/body facts commit), then every PASS_SECONDS while shut
-- and occupied. Re-closing atomically replaces any pending timer. A separate
-- round-scoped PRUNE_TIMER releases preserved organs and forgets watches for
-- natively destroyed chambers (where `entity.despawn.done` never fires), and
-- drops the fault of a program changed since.
function chamber_watch.start(chamber: Handle): ()
	if chamber.alive ~= true then
		return
	end
	watch_of(chamber)
	sim.timer.schedule({
		id = chamber_watch.WATCH_TIMER,
		scope = chamber,
		delay_seconds = sim.seconds(1),
	})
	schedule_prune()
end

function chamber_watch.on_timer_fire(ev: TimerFirePayload): ()
	if ev.timer == chamber_watch.PRUNE_TIMER then
		prune_dead()
		return
	end
	if ev.timer ~= chamber_watch.WATCH_TIMER then
		return
	end
	local chamber = ev.scope_entity
	if chamber == nil then
		return
	end
	local watch = watches[tostring(chamber)]
	if watch == nil then
		return
	end
	if pass(watch) then
		sim.timer.schedule({
			id = chamber_watch.WATCH_TIMER,
			scope = chamber,
			delay_seconds = PASS_SECONDS,
		})
	end
end

function chamber_watch.on_despawn(_ev: EntityDespawnDonePayload): ()
	prune_dead()
end

function chamber_watch.reset(): ()
	table.clear(watches)
end

return chamber_watch
