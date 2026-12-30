-- The sound roster (the engine's docs/content-schema/sounds.md): every sound
-- a slot, a `sounds` table or a `sim.sound.play` names, keyed by the
-- assets/sounds.ron delivery key it plays, so an id and its asset are one
-- spelling. A sound is heard 15 tiles through walls (capabilities.luau
-- `hearing`; tg's `ignore_walls = TRUE` default,
-- tgstation/code/game/sound/sound.dm:19); a row says only how it departs.
return {
    -- Computers and their slots (tg computer.dm:313,562,1032).
    computer_start = { asset = "computer_start" },
    computer_end = { asset = "computer_end" },
    card_slide = { asset = "card_slide" },
    terminal_insert_disc = { asset = "terminal_insert_disc" },
    -- Tools at work.
    weld = { asset = "weld" },
    welder_activate = { asset = "welder_activate" },
    welder_deactivate = { asset = "welder_deactivate" },
    crowbar = { asset = "crowbar" },
    crowbar_pry = { asset = "crowbar_pry" },
    wirecutter = { asset = "wirecutter" },
    ratchet = { asset = "ratchet" },
    part_swap = { asset = "part_swap" },
    -- Disassembly and breakage; `smash` is every machine disassembly step's sound.
    smash = { asset = "smash" },
    glass_break = { asset = "glass_break" },
    -- Vendors' and docks' `sounds.dispense`.
    vend = { asset = "vend" },
    -- The shuttle seat's overhead restraint (tg chair.dm:233-234).
    seat_buckle = { asset = "seat_buckle" },
    seat_unbuckle = { asset = "seat_unbuckle" },
    -- Door profiles and bolts. tg windowdoor.dm:252,296,377 and
    -- code/__DEFINES/sound.dm:39 give sparks seven tiles less range.
    windoor_slide = { asset = "windoor_slide" },
    windoor_spark_1 = { asset = "windoor_spark_1", range = 8, volume = 0.75 },
    windoor_spark_2 = { asset = "windoor_spark_2", range = 8, volume = 0.75 },
    windoor_spark_3 = { asset = "windoor_spark_3", range = 8, volume = 0.75 },
    windoor_spark_4 = { asset = "windoor_spark_4", range = 8, volume = 0.75 },
    blastdoor = { asset = "blastdoor" },
    shutter = { asset = "shutter" },
    airlock_open = { asset = "airlock_open" },
    airlock_close = { asset = "airlock_close" },
    -- tg's fire-alarm loop is four random clips at volume 30
    -- (code/datums/looping_sounds/machinery_sounds.dm:167-176).
    fire_alarm_1 = { asset = "fire_alarm_1", volume = 0.3 },
    fire_alarm_2 = { asset = "fire_alarm_2", volume = 0.3 },
    fire_alarm_3 = { asset = "fire_alarm_3", volume = 0.3 },
    fire_alarm_4 = { asset = "fire_alarm_4", volume = 0.3 },
    airlock_bolts_up = { asset = "airlock_bolts_up" },
    airlock_bolts_down = { asset = "airlock_bolts_down" },
    -- Closets, crates and the cadaver chamber.
    crate_open = { asset = "crate_open" },
    crate_close = { asset = "crate_close" },
    locker_open = { asset = "locker_open" },
    locker_close = { asset = "locker_close" },
    closet_lock = { asset = "closet_lock" },
    closet_unlock = { asset = "closet_unlock" },
    morgue_clank = { asset = "morgue_clank" },
    cadaver_alert = { asset = "cadaver_alert" },
    -- Panels and handles: `click` is a switched machine's `sounds.toggle` and
    -- a setpoint panel's `sounds.adjust`; `valve` is the manual valve's wheel
    -- (tg valve.dm:28); `hiss` is a canister's `sounds.open`, its release
    -- coming open.
    click = { asset = "click" },
    valve = { asset = "valve" },
    hiss = { asset = "hiss" },
    switch_click = { asset = "switch_click" },
    -- A lamp's switch: tg plays it to those who can hear it at volume 40
    -- (tgstation/code/game/objects/items/devices/flashlight.dm:40-42,97).
    flashlight_on = { asset = "flashlight_on", volume = 0.4 },
    flashlight_off = { asset = "flashlight_off", volume = 0.4 },
    -- A belt lever thrown to a running position and back (tg conveyor.dm:520,530,
    -- volume 40).
    lever_start = { asset = "lever_start", volume = 0.4 },
    lever_stop = { asset = "lever_stop", volume = 0.4 },
    -- The crusher's ram meeting its bed, quieter than one blow for repeating.
    crusher_strike = { asset = "crusher_strike", volume = 0.6 },
    -- Liquids and sprays.
    drink = { asset = "drink" },
    spray = { asset = "spray" },
    slosh = { asset = "slosh" },
    paint_spray = { asset = "paint_spray" },
    -- Body noises from the base-cold emotes (emote.dm:379-420): tg plays an
    -- emote's sound only to those who see it (`sound_wall_ignore = FALSE`,
    -- tgstation/code/datums/emotes.dm:61,146).
    sneeze = { asset = "sneeze", through_walls = false, crossing = "sound" },
    cough = { asset = "cough", through_walls = false, crossing = "sound" },
    -- Games.
    dice_roll = { asset = "dice_roll" },
    card_flip = { asset = "card_flip" },
    card_shuffle = { asset = "card_shuffle" },
    -- Picking a thing up and setting it down. tg plays these to those who
    -- see it (`sound_chain`, tgstation/code/game/objects/items.dm:672).
    crowbar_pickup = { asset = "crowbar_pickup", through_walls = false, crossing = "sound" },
    crowbar_drop = { asset = "crowbar_drop", through_walls = false, crossing = "sound" },
    wrench_pickup = { asset = "wrench_pickup", through_walls = false, crossing = "sound" },
    wrench_drop = { asset = "wrench_drop", through_walls = false, crossing = "sound" },
    screwdriver_pickup = { asset = "screwdriver_pickup", through_walls = false, crossing = "sound" },
    screwdriver_drop = { asset = "screwdriver_drop", through_walls = false, crossing = "sound" },
    welder_pickup = { asset = "welder_pickup", through_walls = false, crossing = "sound" },
    welder_drop = { asset = "welder_drop", through_walls = false, crossing = "sound" },
    wirecutter_pickup = { asset = "wirecutter_pickup", through_walls = false, crossing = "sound" },
    wirecutter_drop = { asset = "wirecutter_drop", through_walls = false, crossing = "sound" },
    multitool_pickup = { asset = "multitool_pickup", through_walls = false, crossing = "sound" },
    multitool_drop = { asset = "multitool_drop", through_walls = false, crossing = "sound" },
    rpd_pickup = { asset = "rpd_pickup", through_walls = false, crossing = "sound" },
    rpd_drop = { asset = "rpd_drop", through_walls = false, crossing = "sound" },
    toolbox_pickup = { asset = "toolbox_pickup", through_walls = false, crossing = "sound" },
    toolbox_drop = { asset = "toolbox_drop", through_walls = false, crossing = "sound" },
    toolbelt_pickup = { asset = "toolbelt_pickup", through_walls = false, crossing = "sound" },
    toolbelt_drop = { asset = "toolbelt_drop", through_walls = false, crossing = "sound" },
    backpack_pickup = { asset = "backpack_pickup", through_walls = false, crossing = "sound" },
    backpack_drop = { asset = "backpack_drop", through_walls = false, crossing = "sound" },
    analyzer_pickup = { asset = "analyzer_pickup", through_walls = false, crossing = "sound" },
    analyzer_drop = { asset = "analyzer_drop", through_walls = false, crossing = "sound" },
    id_card_pickup = { asset = "id_card_pickup", through_walls = false, crossing = "sound" },
    id_card_drop = { asset = "id_card_drop", through_walls = false, crossing = "sound" },
    cloth_pickup = { asset = "cloth_pickup", through_walls = false, crossing = "sound" },
    cloth_drop = { asset = "cloth_drop", through_walls = false, crossing = "sound" },
    metal_pickup = { asset = "metal_pickup", through_walls = false, crossing = "sound" },
    metal_drop = { asset = "metal_drop", through_walls = false, crossing = "sound" },
    glass_pickup = { asset = "glass_pickup", through_walls = false, crossing = "sound" },
    glass_drop = { asset = "glass_drop", through_walls = false, crossing = "sound" },
    rod_pickup = { asset = "rod_pickup", through_walls = false, crossing = "sound" },
    gas_tank_pickup = { asset = "gas_tank_pickup", through_walls = false, crossing = "sound" },
    gas_tank_drop = { asset = "gas_tank_drop", through_walls = false, crossing = "sound" },
    helmet_pickup = { asset = "helmet_pickup", through_walls = false, crossing = "sound" },
    helmet_drop = { asset = "helmet_drop", through_walls = false, crossing = "sound" },
    grenade_pickup = { asset = "grenade_pickup", through_walls = false, crossing = "sound" },
    grenade_drop = { asset = "grenade_drop", through_walls = false, crossing = "sound" },
    smg_pickup = { asset = "smg_pickup", through_walls = false, crossing = "sound" },
    smg_drop = { asset = "smg_drop", through_walls = false, crossing = "sound" },
    -- Medicine.
    defib_charge = { asset = "defib_charge" },
    defib_zap = { asset = "defib_zap" },
    defib_success = { asset = "defib_success" },
    defib_failed = { asset = "defib_failed" },
    surgery_scalpel1 = { asset = "surgery_scalpel1" },
    surgery_scalpel2 = { asset = "surgery_scalpel2" },
    surgery_retractor1 = { asset = "surgery_retractor1" },
    surgery_retractor2 = { asset = "surgery_retractor2" },
    surgery_hemostat1 = { asset = "surgery_hemostat1" },
    surgery_cautery1 = { asset = "surgery_cautery1" },
    surgery_cautery2 = { asset = "surgery_cautery2" },
    surgery_saw = { asset = "surgery_saw" },
    surgery_organ1 = { asset = "surgery_organ1" },
    surgery_organ2 = { asset = "surgery_organ2" },
    surgery_bone_gel = { asset = "surgery_bone_gel" },
    screwdriver_use = { asset = "screwdriver_use" },
    doorclick = { asset = "doorclick" },
    health_analyzer_scan = { asset = "health_analyzer_scan" },
    twobeep_high = { asset = "twobeep_high" },
    -- The steam turbine's damage alarm: tg plays it at volume 100 with a
    -- range of 30 (turbine.dm:662); tg's falloff distance of 10 has no field.
    engine_alert1 = { asset = "engine_alert1", range = 30, volume = 1 },
    -- Gravity battery quench warning alarm and cryogenic vessel rupture hiss
    -- (`lib/power/grav_quench.luau`): reuses shipped clips with deck-wide carry.
    grav_quench_alarm = { asset = "engine_alert1", range = 32, carry_levels = 2, volume = 1 },
    grav_quench_rupture = { asset = "hiss", range = 32, carry_levels = 2, volume = 1 },
    -- High-voltage electrical arcs and shocks (`lib/electrocution.luau`,
    -- `lib/tesla_arc.luau`, `fixtures/power/grounding_rod.luau`).
    tesla_shock = { asset = "tesla_shock", range = 16, volume = 0.85 },
    tesla_bolt = { asset = "tesla_bolt", range = 24, volume = 0.9 },
    tesla_spark_1 = { asset = "windoor_spark_1", range = 10, volume = 0.75 },
    tesla_spark_2 = { asset = "windoor_spark_2", range = 10, volume = 0.75 },
    tesla_spark_3 = { asset = "windoor_spark_3", range = 10, volume = 0.75 },
    tesla_spark_4 = { asset = "windoor_spark_4", range = 10, volume = 0.75 },
    -- A shuttle's engines (`lib/shuttles/engines.luau`). tg plays the near clip
    -- within the hull's longer side and the muffled one to 2.5 times that
    -- (mobile_port.dm:677-678), never both: 13 tiles for the liner, 32 at the
    -- engine's cap.
    shuttle_begin = { asset = "shuttle_begin", range = 13 },
    shuttle_begin_far = { asset = "shuttle_begin_far", range = 32, beyond = 13, volume = 0.6 },
    shuttle_launch = { asset = "shuttle_launch", range = 13 },
    shuttle_launch_far = { asset = "shuttle_launch_far", range = 32, beyond = 13, volume = 0.6 },
    shuttle_arrive = { asset = "shuttle_arrive", range = 13 },
    shuttle_arrive_far = { asset = "shuttle_arrive_far", range = 32, beyond = 13, volume = 0.6 },
    -- Violence.
    grenade_arm = { asset = "grenade_arm" },
    punch = { asset = "punch" },
    gib = { asset = "gib" },
    scream = { asset = "scream" },
    smg_shot = { asset = "smg_shot" },
    smg_rack = { asset = "smg_rack" },
    -- A blast is heard across the deck and through the decks beside it. tg
    -- plays it to every listener on the blast's z: up to its far distance
    -- (15 for a frag grenade), then as an echo "through the hull"
    -- (tgstation/code/controllers/subsystem/explosions.dm:378-380,548,561),
    -- walls never asked. The range is the engine's cap; tg stops at the z
    -- (explosions.dm:535), and a level here is a deck of the same hull, so
    -- the echo carries two decks up and down.
    explosion = { asset = "explosion", range = 32, carry_levels = 2 },
    -- Outdoor weather ambient loops (`weathers/rain.luau`, `weathers/storm.luau`).
    weather_rain = { asset = "weather_rain" },
    weather_wind = { asset = "weather_wind" },
    -- Radiation detection, alarms and decontamination showers.
    geiger_click = { asset = "geiger_click", range = 8, volume = 0.45, through_walls = false, crossing = "sound" },
    geiger_buzz = { asset = "geiger_buzz", range = 8, volume = 0.45, through_walls = false, crossing = "sound" },
    radiation_alarm = { asset = "radiation_alarm", volume = 0.5 },
    shower_start = { asset = "shower_start", range = 8, volume = 0.5, through_walls = false, crossing = "sound" },
    shower_loop = { asset = "shower_loop", range = 8, volume = 0.45, through_walls = false, crossing = "sound" },
    shower_end = { asset = "shower_end", range = 8, volume = 0.5, through_walls = false, crossing = "sound" },
}
