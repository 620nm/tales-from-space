-- Tales from Space's equipment surface.  The engine indexes this roster
-- without learning any of its ids or labels.
--
-- tg models the same idea as `/datum/inventory_slot/human` declarations,
-- not a closed wire enum: code/_onclick/hud/human.dm:80-129.  The slot
-- flags those declarations reference are in code/__DEFINES/inventory.dm:27-92.
return {
    -- `breathes` and `seals` are the two capabilities a native
    -- mechanism may look for. tg splits the same facts across slot
    -- flags: MASKINTERNALS is what a supply line reaches lungs through
    -- (code/__DEFINES/obj_flags.dm:84) and STOPSPRESSUREDAMAGE is what
    -- keeps a vacuum off skin (:80). Here they are properties of the
    -- PLACE, so the engine never has to know a face from a torso.
    equipment = {
        { id = "id", label = "ID" },
        -- Coverage shares sum to 1.00 across worn clothing slots
        -- (docs/RADIATION.md; the engine's docs/radiation/shielding-and-films.md §3).
        -- Declaration order is inner-to-outer: `uniform` and `suit` both take
        -- ground/touch surface-film contact so a worn suit catches dust over a
        -- uniform, while a uniform alone still shields bare skin (§5).
        {
            id = "uniform",
            label = "Uniform",
            body_share = 0.05,
            ground_contact = true,
            touch_contact = true,
        },
        {
            id = "suit",
            label = "Suit",
            insulates = true,
            body_share = 0.70,
            ground_contact = true,
            touch_contact = true,
        },
        -- tg ITEM_SLOT_EYES: glasses, and the HUDs that ride them. Roster
        -- order is draw order: GLASSES_LAYER sits over SUIT_LAYER and under
        -- BELT_LAYER (code/__DEFINES/mobs.dm:836-840).
        { id = "eyewear", label = "Eyes", body_share = 0.02 },
        { id = "belt", label = "Belt" },
        { id = "back", label = "Back", quick_store = true },
        { id = "mask", label = "Mask", body_share = 0.03 },
        -- Drawn over the mask: tg's HEAD_LAYER sits above FACEMASK_LAYER
        -- (code/__DEFINES/mobs.dm).
        { id = "headwear", label = "Head", body_share = 0.20 },
    },

    -- TfS names the derived capacities; `port` opts only the two
    -- engine-scaled roles into native consumers. tg separates these same
    -- consumers across movement, senses and carbon life code rather than
    -- declaring a universal body vocabulary
    -- (code/modules/mob/mob_helpers.dm:37-85;
    -- code/modules/mob/living/carbon/carbon.dm:675-692).
    capacity_roles = {
        { id = "consciousness" },
        { id = "moving", port = "movement_scale" },
        { id = "manipulation" },
        { id = "sight", port = "sight_scale" },
        { id = "hearing" },
        { id = "speech" },
        { id = "breathing" },
        { id = "blood" },
        { id = "metabolism" },
    },
    circulation_rate_role = "metabolism",

    -- Formula names are content ids. Sources are engine bookkeeping ports;
    -- tg's carbon health update sums brute, burn, toxin and oxygen loss at
    -- code/modules/mob/living/carbon/carbon.dm:424-433.
    properties = {
        { id = "health", expr = "health_fraction" },
        { id = "damage", expr = "damage_fraction" },
        { id = "oxy", expr = { pool = "oxy" } },
        { id = "tox", expr = { pool = "tox" } },
        { id = "blood", expr = "fluid_fraction" },
        { id = "supply_kpa", initial = false },
        { id = "core_temperature_k", expr = "core_temperature_k" },
        { id = "dose_rate_sv_s", expr = "dose_rate_sv_s" },
        { id = "dose_burden_sv", expr = "dose_burden_sv" },
        { id = "dose_lifetime_sv", expr = "dose_lifetime_sv" },
        { id = "deceased", initial = 0 },
    },

    -- The private HUD is a pack-owned list too. Pools/properties are generic
    -- indexed reads; the ports are native atmosphere telemetry mechanisms.
    readouts = {
        { id = "brute", label = "Brute", pool = "brute" },
        { id = "burn", label = "Burn", pool = "burn" },
        { id = "oxy", label = "Oxygen loss", pool = "oxy" },
        { id = "tox", label = "Toxin load", pool = "tox" },
        { id = "pressure", label = "Pressure", port = "ambient_pressure", step = 0.1 },
        {
            id = "temperature",
            label = "Temperature",
            suffix = " °C",
            port = "ambient_temperature_c",
            step = 0.1,
        },
        { id = "tank", label = "Tank", property = "supply_kpa" },
    },

    -- The medical HUD is tg's HEALTH_HUD / STATUS_HUD cell
    -- (`code/__DEFINES/atom_hud.dm:7-9`, `code/modules/mob/mob.dm:183-197`),
    -- shown to wearers (`code/datums/hud.dm:30`) and lenses that see concealed
    -- bodies (`code/__DEFINES/ghost.dm:63`).
    status_displays = {
        {
            id = "medhud",
            property = "health",
            audience = { "revealed", "sees_concealed" },
            anchor = "cell",
            -- RoundHealth's bands, health/maxHealth*100 as a fraction
            -- (code/game/data_huds.dm:107-153); DM's switch takes the
            -- first matching range, so each shared edge reads the upper
            -- band. The last row is its `else` (health-100).
            style = {
                steps = {
                    { at_least = 1, sprite = "medhud_100" },
                    { at_least = 0.90625, sprite = "medhud_93_75" },
                    { at_least = 0.84375, sprite = "medhud_87_5" },
                    { at_least = 0.78125, sprite = "medhud_81_25" },
                    { at_least = 0.71875, sprite = "medhud_75" },
                    { at_least = 0.65625, sprite = "medhud_68_75" },
                    { at_least = 0.59375, sprite = "medhud_62_5" },
                    { at_least = 0.53125, sprite = "medhud_56_25" },
                    { at_least = 0.46875, sprite = "medhud_50" },
                    { at_least = 0.40625, sprite = "medhud_43_75" },
                    { at_least = 0.34375, sprite = "medhud_37_5" },
                    { at_least = 0.28125, sprite = "medhud_31_25" },
                    { at_least = 0.21875, sprite = "medhud_25" },
                    { at_least = 0.15625, sprite = "medhud_18_75" },
                    { at_least = 0.09375, sprite = "medhud_12_5" },
                    { at_least = 0.01, sprite = "medhud_6_25" },
                    { at_least = -0.5, sprite = "medhud_0" },
                    { at_least = -0.85, sprite = "medhud_m50" },
                    { at_least = -0.99, sprite = "medhud_m85" },
                    { sprite = "medhud_m100" },
                },
            },
            -- IS_DEAD_OR_FAKING reads "health-100" whatever health says
            -- (code/game/data_huds.dm:108-109): step 20. Dead is either
            -- line content/bodies/human.luau stops a body on: `dead`, or
            -- `undone` (a stopped heart), which outlasts healing.
            force = { threshold = { "dead", "undone" }, step = 20 },
            -- med_hud_set_status (code/game/data_huds.dm:179-186):
            -- huddead when dead, hudhealthy otherwise.
            icons = {
                { id = "healthy", sprite = "medhud_healthy" },
                { id = "dead", sprite = "medhud_dead", threshold = "dead" },
                { id = "undone", sprite = "medhud_dead", threshold = "undone" },
            },
            default_icon = "healthy",
        },
    },

    -- Pool ids and placement belong to TfS. tg keeps brute/burn on bodyparts
    -- (`receive_damage`, code/modules/surgery/bodyparts/_bodyparts.dm:780-803)
    -- and oxygen/toxin loss on the mob (`updatehealth`,
    -- code/modules/mob/living/carbon/carbon.dm:424-433).
    pools = {
        { id = "brute", label = "Brute", storage = "attachment" },
        { id = "burn", label = "Burn", storage = "attachment" },
        { id = "oxy", label = "Oxygen loss", storage = "owner" },
        { id = "tox", label = "Toxin load", storage = "owner" },
    },
    -- get_random_valid_zone uses 80% for aimed/default melee and +10 while
    -- lying (code/_onclick/item_attack.dm:321-326). Thrown and shrapnel
    -- impacts pass their 65% aim_chance in content/lib/impact.luau
    -- (code/modules/mob/living/living_defense.dm:263-264).
    -- A missing aimed limb falls to the chest: get_bodypart(random_zone) || get_bodypart()
    -- (code/modules/mob/living/carbon/damage_procs.dm:23).
    aim = { aimed = 80, lying_bonus = 10, absent = "default_zone" },
}
