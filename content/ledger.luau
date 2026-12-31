-- Which engine announcements this pack keeps durable (the engine's
-- docs/ledger/streams.md): one sealed log of every row per round, the
-- audit and replay record staff read (docs/STAFF.md), and a rolling one of
-- source output writes. `kinds` are this pack's
-- own rows (the engine's docs/luau-api/ledger.md).
return {
    kinds = {
        -- A print job whose task raised: the machine, whether the job or its
        -- notice failed, and the error text (lib/printing.luau).
        ["lunatic/tfs:print_job_failed"] = {
            fields = { machine = "entity", stage = "text", error = "text" },
        },
        -- A device that still awaited its cap of door and latch completions
        -- when another order was issued: they are forgotten, so their
        -- completions are ignored (lib/device_queue.luau).
        ["lunatic/tfs:device_orders_dropped"] = {
            fields = { device = "entity", dropped = "int" },
        },
        -- A shut-in occupant who forced a sealed closet: the latches cleared
        -- (comma-joined ids) and the lock it broke, if the closet declares one
        -- (lib/closets/breakout.luau).
        ["lunatic/tfs:closet_broken_out"] = {
            fields = { container = "entity", body = "body", cleared = "text", broken = "text?" },
        },
        -- A breakout that ended without opening, after its wait or at its
        -- start: `not_inside`, `incapacitated`, `not_secured`,
        -- `latch_unconfirmed` or `open_refused` (lib/closets/breakout.luau).
        ["lunatic/tfs:closet_breakout_lapsed"] = {
            fields = { container = "entity", body = "body", reason = "text" },
        },
        -- A shift timer the engine refused to arm, by refusal word
        -- (lib/shift.luau).
        ["lunatic/tfs:shift_timer_refused"] = {
            fields = { timer = "text", key = "text?", reason = "text" },
        },
        -- A round that did not start: no host map named, or the install of
        -- the named one was refused (lib/map_boot.luau).
        ["lunatic/tfs:map_boot_failed"] = {
            fields = { stage = "text", source = "text?", reason = "text?" },
        },
        -- The warning given at a pad before a landing: the receiving console
        -- unless it is lost, the ship's placement and how many bodies stood under it
        -- (lib/shuttles/warning.luau).
        ["lunatic/tfs:landing_warned"] = {
            fields = { console = "entity?", placement = "text", site = "text", on_pad = "int" },
        },
        -- A map for a ship to fly on is ready: its name, which ends in the letter
        -- of its service, and the seconds since it was asked for
        -- (lib/shuttles/ship_maps.luau).
        ["lunatic/tfs:ship_map_ready"] = {
            fields = { logical = "text", seconds = "real" },
        },
        -- Someone a ship came down on: who, which ship, which service and pad,
        -- and who ordered the trip. A scheduled trip names nobody
        -- (lib/shuttles/crush.luau).
        ["lunatic/tfs:crushed"] = {
            fields = {
                body = "body",
                mind = "mind?",
                ship = "text",
                placement = "text",
                site = "text",
                sent_by = "mind?",
                sender_name = "text?",
                area = "text?",
            },
        },
        -- Whoever or whatever left a ship in the air: which ship and service, the
        -- tile it came to rest on, the levels it fell, and its fate: `fell`,
        -- `adrift` in space, set down at the `terminal`, or `gone`, a loose thing
        -- with no room anywhere (lib/shuttles/overboard.luau).
        ["lunatic/tfs:overboard"] = {
            fields = {
                who = "entity",
                mind = "mind?",
                ship = "text?",
                placement = "text",
                fate = "text",
                x = "int",
                y = "int",
                z = "int",
                levels = "real",
                area = "text?",
            },
        },
        -- Somebody a door closed on: who, which door, and who had it shut. A
        -- scheduled closing names nobody (lib/door_crush.luau).
        ["lunatic/tfs:door_crushed"] = {
            fields = {
                body = "body",
                mind = "mind?",
                door = "text",
                shut_by = "mind?",
                shut_by_name = "text?",
                area = "text?",
            },
        },
        -- A crewman admitted to a job: body, mind, and job id
        -- (lib/crew/admission_record.luau).
        ["lunatic/tfs:joined_job"] = {
            fields = { body = "body", mind = "mind?", job = "text" },
        },
        -- A Mind's crew role claim committed on the join board (cohort claim in
        -- `round.start` or late-join seat in `entity.spawn.done`;
        -- lib/crew/join_board.luau).
        ["lunatic/tfs:role_claimed"] = {
            fields = { mind = "mind", job = "text" },
        },
        -- The shift's running fire tally when a tile catches fire or goes out:
        -- `kind` is `"fires_lit"` or `"fires_out"` and `count` is the round
        -- total (content/main.luau).
        ["lunatic/tfs:fire_count"] = {
            fields = { kind = "text", count = "int", area = "text?" },
        },
        -- A crewman poking another body (bodies/human.luau).
        ["lunatic/tfs:poked"] = {
            fields = { target = "entity" },
        },
        -- A device starting or stopping a strange disk's looping song
        -- (lib/file_readers/strange_disk.luau).
        ["lunatic/tfs:strange_disk_audio"] = {
            fields = { device = "entity", playing = "bool", notes = "int?" },
        },
        -- First breath of an inhalable gas per body per round (lib/breathing.luau).
        ["lunatic/tfs:inhaled"] = {
            fields = { target = "body", substance = "text" },
        },
        -- Internals valve opened on a carried tank (lib/breathing.luau).
        ["lunatic/tfs:internals_opened"] = {
            fields = { target = "body", tank = "item" },
        },
        -- Internals valve shut or forced off (lib/breathing.luau).
        ["lunatic/tfs:internals_closed"] = {
            fields = { target = "body", forced = "bool" },
        },
        -- Cross-body equipment removal (lib/strip.luau).
        ["lunatic/tfs:stripped"] = {
            fields = { actor = "body", target = "body", slot = "text", item = "entity" },
        },
        -- Cross-body equipment placement (lib/strip.luau).
        ["lunatic/tfs:dressed"] = {
            fields = { actor = "body", target = "body", slot = "text", item = "entity" },
        },
        -- Operator switching an air alarm's operating mode (lib/atmos/air_alarm_control.luau).
        ["lunatic/tfs:air_alarm_mode"] = {
            fields = { alarm = "entity", mode = "text", members = "int", area = "text?" },
        },
        -- Operator changing an air alarm's TLV preset or bounds (lib/atmos/air_alarm_control.luau).
        ["lunatic/tfs:air_alarm_threshold"] = {
            fields = {
                alarm = "entity",
                preset = "text?",
                metric = "text?",
                bound = "text?",
                value = "real?",
                reset = "bool?",
                area = "text?",
            },
        },
        -- Somebody setting a ceiling light from a laptop (lib/light_page.luau).
        ["lunatic/tfs:light_set"] = {
            fields = { light = "entity", by = "entity", color = "text?", brightness = "real?" },
        },
        -- Victim forensics recorded against a deck blood decal instance
        -- (lib/bloodshed.luau).
        ["lunatic/tfs:deck_blood_forensics"] = {
            fields = { instance = "int", victim = "text", dna = "int?", blood_type = "text?" },
        },
        -- A department filing a research request on a research core
        -- (lib/research/queue.luau).
        ["lunatic/tfs:research_request_filed"] = {
            fields = {
                core = "entity",
                request_id = "int",
                node = "text",
                dept = "text",
                requester = "text",
                actor = "body?",
                mind = "mind?",
            },
        },
        -- The Research Director approving and promoting a queued request to the front
        -- (lib/research/queue.luau).
        ["lunatic/tfs:research_request_approved"] = {
            fields = {
                core = "entity",
                request_id = "int",
                node = "text",
                actor = "body?",
                mind = "mind?",
            },
        },
        -- The Research Director moving a queued request to another slot
        -- (lib/research/queue.luau).
        ["lunatic/tfs:research_request_reordered"] = {
            fields = {
                core = "entity",
                request_id = "int",
                node = "text",
                from_index = "int",
                to_index = "int",
                actor = "body?",
                mind = "mind?",
            },
        },
        -- The Research Director refusing a queued request with a reason
        -- (lib/research/queue.luau).
        ["lunatic/tfs:research_request_refused"] = {
            fields = {
                core = "entity",
                request_id = "int",
                node = "text",
                reason = "text",
                actor = "body?",
                mind = "mind?",
            },
        },
        -- A queued research request auto-closed because a choice group or tree rule
        -- made the node impossible (lib/research/queue.luau).
        ["lunatic/tfs:research_request_closed"] = {
            fields = {
                core = "entity",
                request_id = "int",
                node = "text",
                reason = "text",
            },
        },
        -- A queued research request fulfilled when its node unlocks
        -- (lib/research/queue.luau).
        ["lunatic/tfs:research_request_fulfilled"] = {
            fields = {
                core = "entity",
                request_id = "int",
                node = "text",
                dept = "text",
                auto = "bool",
            },
        },
    },
    streams = {
        audit = { scope = "round", select = { groups = { "all" } } },
        -- The watts scripts set on sources and the leases that lapse
        -- (`source_output_set`): a turbine renews its watts every pass, so
        -- they roll apart from the record (lib/power/steam_turbine_turns.luau).
        telemetry = { scope = "rolling", select = { kinds = { "source_output_set" } } },
    },
}
