local body_heat = require("@lib/medical/body_heat")

-- The human body plan (docs/BIOLOGY.md §1–§2, §4).
-- Everything a crewman IS: seven slots a blow can land on, nine sockets
-- organs fit in, five and a half liters of blood, and the eleven
-- capacities that decide what any of that lets them do. The engine
-- names none of it — it knows roles, body scalars and the formula
-- operators, and reads this file for the rest.
--
-- Numbers carry their tgstation cite. Anything without one is marked
-- NOT PORTED and is a Tales from Space choice.
local content = {
    id = "human",
    lens = "organic",
    entity_class = "outfitted",
    visual_layer = "standing_mob",
    lying_visual_layer = "lying_mob",
    name = "human",
    -- The ONE identifying picture: what an examine icon draws, out of
    -- any world context. The world view is a colored layer stack the
    -- `looks` block at the bottom of this table composes
    -- (docs/LOOKS.md §2), which is a different question with a
    -- different answer.
    --
    -- No `sprite_dead`: lying down is posture on the wire now, turned
    -- client-side, so there is no second whole-body picture to swap to.
    sprite = "human",
    playable = true,
    crossing = "walk",
    occupancy = { "mob" },
    -- Adult human vertical standing/lying heights for liquid submersion
    -- (NOT PORTED, TfS choice).
    -- The core temperature, what moves it and what past its limits costs
    -- (lib/medical/body_heat.luau).
    heat = body_heat.PLAN,
    height_m = 2.0,
    state_heights = { standing = 2.0, lying = 0.5 },
    -- Human-sized bodies use tg's MOB_SIZE_HUMAN (`code/__DEFINES/mobs.dm:62-66`).
    containment_size = 2,
    -- TfS's adult body mass for impulse exchange. The engine never infers
    -- mass from a body roster or from worn items.
    motion_response = {
        mass = 80.0,
        restitution = 0.1,
        friction = 0.8,
        half_extent = 0.25,
        public_contacts = true,
    },

    max_health = 100, -- MAX_LIVING_HEALTH, code/__DEFINES/mobs.dm:236

    -- The lines a crewman's numbers can be on either side of. The engine
    -- latches which side and says so on `body.threshold.done`; the handler
    -- at the bottom of this file decides what any of it means, because
    -- "crit" and "dead" are Tales from Space's words and not the
    -- engine's (docs/BIOLOGY.md §3.4).
    thresholds = {
        -- HEALTH_THRESHOLD_CRIT / MAX_LIVING_HEALTH = 0.
        -- code/__DEFINES/combat.dm:88; code/__DEFINES/mobs.dm:236.
        { id = "crit", property = "health", at_most = 0 },
        -- HEALTH_THRESHOLD_DEAD / MAX_LIVING_HEALTH = -1.
        -- code/__DEFINES/combat.dm:90; code/__DEFINES/mobs.dm:236.
        { id = "dead", property = "health", at_most = -1 },
        -- The native end-conditions as one reading: a `lethal` capacity
        -- at zero, a `vital` part or organ gone or failed, blood past
        -- `dead_below`. Losing the head is dying of it.
        { id = "undone", port = "viability", at_most = 0 },
        -- Knockout threshold: below 0.30 on the rounded 0.01 capacity grid.
        { id = "unconscious", capacity = "consciousness", at_most = 0.29 },
        -- Sensory and grip gates driven by capacities into body facts.
        { id = "deaf", capacity = "hearing", at_most = 0 },
        { id = "mute", capacity = "speech", at_most = 0 },
        { id = "no_grip", capacity = "manipulation", at_most = 0 },
    },
    -- The line that holds a body down and still lets it crawl. The engine
    -- derives that from the latch, so a body healed back over `crit` is
    -- steerable again and the handler at the bottom writes nothing for
    -- it. tg's soft crit is this state (`stat == SOFT_CRIT`,
    -- carbon/carbon.dm:682-683); its hard crit is the `consciousness`
    -- term below.
    incapacitated_while = { "crit" },
    -- One step costs `base_ms`, plus `lying_add_ms` while the body lies
    -- and `incapacitated_add_ms` while `crit` holds it. tg sums the same
    -- modifiers into one delay (movespeed/_movespeed_modifier.dm:185-194)
    -- and spends it per step (mob/mob_movement.dm:101,134), in
    -- deciseconds:
    --   * `lying_add_ms` 400: CRAWLING_ADD_SLOWDOWN 4
    --     (__DEFINES/combat.dm:133), added on going prone
    --     (carbon/carbon.dm:411-418; movespeed/modifiers/mobs.dm:130-132).
    --   * `incapacitated_add_ms` 200: SOFTCRIT_ADD_SLOWDOWN 2
    --     (__DEFINES/combat.dm:131), added while crawling, which "will
    --     also apply at the same time" (:130; carbon/carbon.dm:440-443;
    --     movespeed/modifiers/mobs.dm:126-128). A crit body crawls
    --     200 + 400 + 200 = 800 ms.
    --   * `base_ms` 200 is NOT PORTED: tg's run modifier is RUN_DELAY 1.5
    --     (movespeed/modifiers/mobs.dm:66-68; config/game_options.txt:36),
    --     150 ms on a 20 Hz world (config/config.txt:270). Tales from
    --     Space keeps the 200 ms step its crew have always walked.
    -- No `speed` curve: the engine's default, the `moving` capacity level
    -- itself, is the crippled-leg slowdown this pack already means.
    pace = { base_ms = 200, lying_add_ms = 400, incapacitated_add_ms = 200 },
    -- The medical HUD reads this body (content/part_tree.luau); its force
    -- and its icons name the `dead` and `undone` lines above.
    status_displays = { "medhud" },
    -- Two graspers mirror tg's default human count (living_defines.dm:120).
    graspers = { "left_grasper", "right_grasper" },
    seats = {
        left_grasper = { layout = "single", wields = true, shows = true },
        right_grasper = { layout = "single", wields = true, shows = true },
        brain = { layout = "single", mind_seat = true },
    },
    default_zone = "chest",
    -- The selector's own figure, off tg's default HUD style
    -- (icons/hud/screen_midnight.dmi, `ui_style`); the per-part
    -- `doll_sprite` highlights above are the overlay states tg draws
    -- over it (screen_objects.dm:817-821).
    doll_sprite = "target_doll",
    -- The one timed posture hold: `body:hold_posture("knockdown", s)`
    -- floors the body, one call clamped to a minute.
    postures = {
        knockdown = { floors = true, stops_remote = true, max_seconds = 60 },
        stun = { floors = false, incapacitates = true, max_seconds = 60 },
    },
    pool_coeff = { brute = 1, burn = 1, oxy = 1, tox = 1 }, -- pool_coeff, basic.dm:51

    -- Hit weights are tg's own walk over the parts a body actually
    -- has: 1 for the chest and the head, 4 for everything else
    -- (`get_random_valid_zone`, code/modules/mob/mob_helpers.dm:66-72,
    -- the same numbers as the `ran_zone` fallback table at :39).
    --
    -- The pelvis's 4 is an EXTENSION of that rule, not a copy of a
    -- number. tg's walk enumerates real bodyparts and tg has no groin
    -- bodypart at all — the precise zone folds into the chest
    -- (`check_zone`, mob_helpers.dm:10-28) — so there is nothing to
    -- port. Reading the rule literally puts the pelvis in "everything
    -- else", and the consequence is real: the total weight goes 18 → 22,
    -- which dilutes every OFF-AIM share (an unaimed blow finds the chest
    -- 1/22 of the time where it used to find it 1/18). Aimed blows are
    -- unaffected — those are the 80/90% in `content/part_tree.luau`.
    --
    -- Losing the head or the chest is death — the brain leaves with the
    -- head (organ_movement.dm:210-213); the pelvis carries no socket and
    -- no capacity, so losing it is survivable.
    --
    -- `doll` is the target selector's region for the part, `{x, y, w, h}`
    -- in the unit square with the origin top left, and it is tg's own
    -- pixel switch converted: `get_zone_at`
    -- (code/_onclick/hud/screen_objects/screen_objects.dm:764-800) reads
    -- a 32x32 icon in BYOND's bottom-up coordinates, so an icon_y range
    -- a..b becomes y = (32 - b) / 32 with h = (b - a + 1) / 32, and an
    -- icon_x range c..d becomes x = (c - 1) / 32 with w = (d - c + 1)/32.
    -- The rectangles therefore line up with `target_doll` below, which
    -- is the picture tg's switch was drawn against.
    --
    -- The bands are tg's exactly, the groin included: icon_y 10..13,
    -- icon_x 12..20 is the pelvis and the chest reads 14..22, as tg
    -- does. (An earlier plan with no pelvis gave that strip to the
    -- chest rather than leave a dead band through the torso; there is
    -- a part under it now, so the divergence is gone.)
    --
    -- `target_slot` is which numbered target key aims here, laid out as
    -- the numpad over a body facing you: 8 the head, 4/5/6 the arms and
    -- the chest, 1/3 the legs (code/datums/keybinding/mob.dm:161-229).
    -- 2 is tg's groin, bound here to the pelvis
    -- (`target_body_groin`, :217-222). 7 and 9 are tg's eyes and mouth
    -- and stay unbound, because this body has no such parts and a key
    -- that aims at nothing is better than a key that aims somewhere
    -- surprising.
    -- Several parts may share a slot; the key then cycles them, which is
    -- how tg's 8 walks head -> eyes -> mouth and how it would here.
    parts = {
        {
            id = "head",
            label = "head",
            doll = { 0.34375, 0.06250, 0.28125, 0.25000 },
            doll_sprite = "target_head",
            target_slot = 8,
            default = "human_head",
            hit_weight = 1,
            vital = true,
        },
        {
            id = "chest",
            label = "chest",
            doll = { 0.34375, 0.31250, 0.28125, 0.28125 },
            doll_sprite = "target_chest",
            target_slot = 5,
            default = "human_chest",
            hit_weight = 1,
            vital = true,
        },
        {
            id = "pelvis",
            label = "pelvis",
            doll = { 0.34375, 0.59375, 0.28125, 0.12500 },
            doll_sprite = "target_pelvis",
            target_slot = 2,
            default = "human_pelvis",
            hit_weight = 4,
        },
        {
            id = "l_arm",
            label = "left arm",
            doll = { 0.62500, 0.31250, 0.12500, 0.40625 },
            doll_sprite = "target_l_arm",
            target_slot = 6,
            default = "human_l_arm",
            hit_weight = 4,
            grasper = "left_grasper",
            -- The far side facing north and east: what it holds draws behind the body.
            held_behind = { "north", "east" },
        },
        {
            id = "r_arm",
            label = "right arm",
            doll = { 0.21875, 0.31250, 0.12500, 0.40625 },
            doll_sprite = "target_r_arm",
            target_slot = 4,
            default = "human_r_arm",
            hit_weight = 4,
            grasper = "right_grasper",
            -- The far side facing north and west: what it holds draws behind the body.
            held_behind = { "north", "west" },
        },
        {
            id = "l_leg",
            label = "left leg",
            doll = { 0.50000, 0.71875, 0.18750, 0.28125 },
            doll_sprite = "target_l_leg",
            target_slot = 3,
            default = "human_l_leg",
            hit_weight = 4,
        },
        {
            id = "r_leg",
            label = "right leg",
            doll = { 0.28125, 0.71875, 0.18750, 0.28125 },
            doll_sprite = "target_r_leg",
            target_slot = 1,
            default = "human_r_leg",
            hit_weight = 4,
        },
    },

    -- The socket carries the zone and the tags; the organ carries its
    -- own health. That split is what lets a removed organ leave a hole
    -- a capacity can see. `requires` lists the part flags the host
    -- part must additionally hold before an organ operation may reach
    -- the socket — tg's per-organ `organ_check`
    -- (operation_organ_manip.dm:279-284).
    sockets = {
        brain = {
            zone = "head",
            tags = { "brain" },
            requires = { "bone_sawed" },
        },
        eyes = { zone = "head", tags = { "eye" } },
        ears = { zone = "head", tags = { "ear" } },
        tongue = { zone = "head", tags = { "tongue" } },
        heart = { zone = "chest", tags = { "heart" }, requires = { "bone_sawed" } },
        lungs = { zone = "chest", tags = { "lung" }, requires = { "bone_sawed" } },
        liver = { zone = "chest", tags = { "liver" }, requires = { "bone_sawed" } },
        stomach = { zone = "chest", tags = { "stomach" }, requires = { "bone_sawed" } },
        appendix = { zone = "chest", tags = {}, requires = { "bone_sawed" } },
    },
    organs = {
        brain = "organ_brain",
        eyes = "organ_eyes",
        ears = "organ_ears",
        tongue = "organ_tongue",
        heart = "organ_heart",
        lungs = "organ_lungs",
        liver = "organ_liver",
        stomach = "organ_stomach",
        appendix = "organ_appendix",
    },

    -- The capacity graph. `min_capable` and the `lerp1` weights are NOT
    -- PORTED: RimWorld's shape with Tales from Space's own constants,
    -- because tg has no capacity model to copy.
    capacities = {
        -- No role: the seat's own pulse. Losing or destroying the brain
        -- is death, and this is the only organ capacity allowed to say so.
        brain = { lethal = true, formula = { "tag", "brain", absent = 1 } },
        -- Latches death when `deceased` is set, keeping `undone` raised even
        -- after wounds heal or a stopped heart is removed.
        life_latch = {
            formula = { "step", "deceased", 0.5, below = 1 },
        },
        pulse = {
            lethal = true,
            formula = { "cap", "life_latch" },
        },

        consciousness = {
            role = "consciousness",
            formula = {
                "product",
                { "cap", "brain" },
                { "lerp1", { "cap", "blood", max = 1 }, 0.2 },
                { "lerp1", { "cap", "breathing", max = 1 }, 0.2 },
                -- OXYLOSS_PASSOUT_THRESHOLD, mobs.dm:14:
                -- a knockout, never a death.
                { "step", "oxy", 50 },
                -- BLOOD_VOLUME_BAD 224/560: tg rolls
                -- blackouts through this band
                -- (blood.dm:242-244); TfS holds the
                -- body under instead.
                { "step", "blood", 0.4, below = 0 },
                -- HEALTH_THRESHOLD_FULLCRIT /
                -- MAX_LIVING_HEALTH = -0.3
                -- (combat.dm:89; mobs.dm:236): tg's
                -- HARD_CRIT, which is out cold rather
                -- than merely in crit. It is a term of
                -- this formula and not a threshold
                -- because being under is a fact the
                -- capacities decide, not a verdict
                -- anybody reaches.
                { "step", "health", -0.3, below = 0 },
            },
        },

        moving = {
            role = "moving",
            min_capable = 0.15,
            formula = {
                "product",
                { "tag", "leg", absent = 1 },
                { "cap", "consciousness", max = 1 },
                { "step", { "cap", "consciousness" }, 0.295, below = 0 },
                { "lerp1", { "cap", "blood" }, 0.2 },
                { "lerp1", { "cap", "breathing" }, 0.2 },
            },
        },

        manipulation = {
            role = "manipulation",
            formula = {
                "product",
                { "tag", "arm", absent = 1 },
                { "cap", "consciousness" },
                { "step", { "cap", "consciousness" }, 0.295, below = 0 },
            },
        },

        sight = {
            role = "sight",
            formula = {
                "product",
                { "tag", "eye", absent = 1 },
                { "cap", "consciousness" },
                { "step", { "cap", "consciousness" }, 0.295, below = 0 },
            },
        },

        hearing = {
            role = "hearing",
            formula = {
                "product",
                { "tag", "ear", absent = 1 },
                { "cap", "consciousness" },
                { "step", { "cap", "consciousness" }, 0.295, below = 0 },
            },
        },

        speech = {
            role = "speech",
            formula = {
                "product",
                { "tag", "tongue", absent = 1 },
                { "tag", "lung", absent = 1 },
                { "cap", "consciousness" },
                { "step", { "cap", "consciousness" }, 0.295, below = 0 },
            },
        },

        -- Lungs, and the depth past which a crewman stops using them.
        -- tg raises `losebreath` for exactly two reasons — lungs that
        -- have failed, and HARD_CRIT (carbon/life.dm:83-90) — and both
        -- are this one number now: the breathing pass misses a breath
        -- when this role reads 0, so the engine applies the fact and
        -- this file decides it.
        --
        -- NOT PORTED: tg's `losebreath += 0.25` in SOFT crit (:89-90).
        -- A quarter of a missed breath is a per-tick roll, and the
        -- boundary that made this a role reading is the same one that
        -- says a per-tick decision is not a handler's to make.
        breathing = {
            role = "breathing",
            formula = {
                "product",
                { "tag", "lung", absent = 1 },
                { "step", "health", -0.3, below = 0 },
            },
        },

        -- Cardiac arrest, as data: oxy 4/s and brute 1/s spread over
        -- whatever parts are left (code/modules/mob/living/carbon/human/life.dm:292-295).
        blood = {
            role = "blood",
            formula = { "tag", "heart", absent = 1 },
            when_zero = { pools = { oxy = 4, brute = 1 } },
        },

        -- ...and liverlessness: tox 0.6/s (carbon/life.dm:746). NOT
        -- CARRIED from tg: the companion 0.5/s random organ damage
        -- (carbon/life.dm:746-747).
        metabolism = {
            role = "metabolism",
            formula = { "tag", "liver", absent = 1 },
            when_zero = { pools = { tox = 0.6 } },
        },
    },

    -- The part flags this species has (docs/SURGERY.md §6.1). Interned
    -- per plan and stored per part as a bitset; operations move between them.
    part_flags = {
        "skin_cut",
        "skin_open",
        "vessels_unclamped",
        "vessels_clamped",
        "organs_cut",
        "bone_drilled",
        "bone_sawed",
        "cavity_open",
    },
    -- Moles per second: tg's units per second x 0.025 (a blood unit is
    -- 0.025 mol, docs/chemistry/tg-bridge.md). UNCLAMPED_VESSELS_BLEEDING
    -- 1.5 and CLAMPED_VESSELS_BLEEDING 0.2, code/__DEFINES/surgery.dm
    -- (bodyparts.dm:217-219); precedence is the highest value the part
    -- holds (_bodyparts.dm:1634-1638).
    part_flag_leaks = { vessels_unclamped = 0.0375, vessels_clamped = 0.005, organs_cut = 0.005 },

    -- What can leak out of the chest's bloodstream (docs/BIOLOGY.md).
    -- Wounds, open vessels and shrapnel drain the blood.
    reservoirs = {
        blood = {
            substance = "blood",
            -- generic_bleedstacks 0.5 u/s a stack x 0.025
            -- (code/modules/surgery/bodyparts/_bodyparts.dm:1629-1630).
            stack_drain_per_s = 0.0125,
            -- BLEED_LYING_FACTOR 0.75: a lying body keeps three quarters of
            -- each part's bleed (code/modules/surgery/bodyparts/_bodyparts.dm:1667-1668).
            lying_factor = 0.75,
            -- BLEED_MAX_STACKS 40: ceiling on standing leak stacks per part
            -- (code/modules/surgery/bodyparts/_bodyparts.dm:1625).
            max_stacks = 40,
        },
    },
    wound_reservoir = "blood",

    -- What a bystander is told about a body, in whole sentences
    -- (docs/LOCALIZATION.md §5). Read from the public layer only.
    examine = {
        lying = "They are lying on the deck.",
        leaking = "They are bleeding.",
        missing = {
            head = "Their head is gone.",
            l_arm = "Their left arm is missing.",
            r_arm = "Their right arm is missing.",
            l_leg = "Their left leg is missing.",
            r_leg = "Their right leg is missing.",
        },
    },

    -- What a crewman LOOKS like: the channels a spawn rolls over and the
    -- draw stack composed from them (the engine's docs/LOOKS.md). The
    -- engine picks rows and multiplies colors; every word below is this
    -- file's.
    --
    -- Ordering is load-bearing in three places: `stack` is the bottom-up
    -- draw order (separate from `parts` above, which is zone order for
    -- hits, the doll and surgery), `roll_order` fixes the spawn RNG draw
    -- sequence, and the FIRST entry of every channel is the plain default
    -- (`caucasian1`, `bald`, `shaved`, `m`; human_defines.dm:20-57,
    -- species_features/basic.dm:54-197).
    looks = {
        channels = {
            -- `pick(MALE, FEMALE)` (create_mob.dm:29-30). The word is the
            -- key `parts` and the rosters below are dimorphic BY, and
            -- nothing else.
            { id = "physique", kind = "select", options = { "m", "f" } },

            -- GLOB.skin_tones (mobs.dm:119-136) with skintone2hex's own
            -- values (surgery/bodyparts/helpers.dm:288-326). The two
            -- non-human tones that proc also answers, `orange` and
            -- `green`, are not in GLOB.skin_tones and are not here.
            {
                id = "skin_tone",
                kind = "palette",
                entries = {
                    { id = "caucasian1", color = "#ffe0d1" },
                    { id = "albino", color = "#fff4e6" },
                    { id = "caucasian2", color = "#fcccb3" },
                    { id = "caucasian3", color = "#e8b59b" },
                    { id = "latino", color = "#d9ae96" },
                    { id = "mediterranean", color = "#c79b8b" },
                    { id = "asian1", color = "#ffdeb3" },
                    { id = "asian2", color = "#e3ba84" },
                    { id = "arab", color = "#c4915e" },
                    { id = "indian", color = "#b87840" },
                    { id = "mixed1", color = "#a57a66" },
                    { id = "mixed2", color = "#87563d" },
                    { id = "mixed3", color = "#725547" },
                    { id = "mixed4", color = "#866e63" },
                    { id = "african1", color = "#754523" },
                    { id = "african2", color = "#471c18" },
                },
            },

            -- `random_hair_color()`: the 36 natural swatches, verbatim and
            -- in source order (mobs.dm:57-69).
            {
                id = "hair_color",
                kind = "color",
                entries = {
                    "#111111",
                    "#362925",
                    "#3B3831",
                    "#41250C",
                    "#412922",
                    "#544C49",
                    "#583322",
                    "#593029",
                    "#703b30",
                    "#714721",
                    "#744729",
                    "#74482a",
                    "#7b746e",
                    "#855832",
                    "#863019",
                    "#8c4734",
                    "#9F550E",
                    "#A29A96",
                    "#A4381C",
                    "#B17B41",
                    "#C0BAB7",
                    "#EFE5E4",
                    "#F7F3F1",
                    "#FFF2D6",
                    "#a15537",
                    "#a17e61",
                    "#b38b67",
                    "#ba673c",
                    "#c89f73",
                    "#d9b380",
                    "#dbc9b8",
                    "#e1621d",
                    "#e17d17",
                    "#e1af93",
                    "#f1cc8f",
                    "#fbe7a1",
                },
            },

            -- The roll gives the beard the hair's color without drawing RNG
            -- (create_mob.dm:37-39).
            { id = "facial_hair_color", kind = "color", inherit_from = "hair_color" },

            -- `random_eye_color()` (mobs.dm:38-55): weighted buckets. The
            -- gray bucket is one weight of 20 spread over seven shades, so
            -- it is seven rows of a seventh of it — the same distribution
            -- written the way a table can hold it. Two slots (`count = 2`)
            -- let a roll color both eyes alike while leaving room to differ.
            --
            -- NOT PORTED: the `albino` bucket (weight 1 of 92), which is a
            -- color tg GENERATES per roll from four hundred combinations
            -- (mobs.dm:53). A fixed table cannot hold a generator, and one
            -- representative hex would be a different number.
            {
                id = "eye_color",
                kind = "color",
                count = 2,
                entries = {
                    { color = "#663300", weight = 20 }, -- COLOR_BROWNER_BROWN, colors.dm:161
                    { color = "#554422", weight = 20 }, -- hazel
                    { color = "#666666", weight = 20 / 7 },
                    { color = "#777777", weight = 20 / 7 },
                    { color = "#888888", weight = 20 / 7 },
                    { color = "#999999", weight = 20 / 7 },
                    { color = "#aaaaaa", weight = 20 / 7 },
                    { color = "#bbbbbb", weight = 20 / 7 },
                    { color = "#cccccc", weight = 20 / 7 },
                    { color = "#3366cc", weight = 15 }, -- blue
                    { color = "#006600", weight = 15 }, -- green
                    { color = "#ffcc00", weight = 1 }, -- amber
                },
            },

            -- `bald` plus 42 styles: tgstation's first 48 hairstyles in
            -- `hair.dm`, minus five. Three of those set
            -- `natural_spawn = FALSE` and are outside the roll tg's own
            -- randomizer makes (hair.dm:123, :137, :183); the other two,
            -- `Boddicker` and `Buzzcut`, bake north frames that are one
            -- flat gray the atlas lint refuses
            -- (assets/sprites/47-human-looks.ron).
            --
            -- So this is the HEAD of the file, not a filter of it.
            -- `natural_spawn` DEFAULTS to true
            -- (_sprite_accessory.dm:47-49) and only fourteen entries in
            -- the whole file opt out, which leaves the styles below this
            -- stretch just as eligible: they are one line each here and
            -- one in the sprite roster, whenever somebody wants them.
            --
            -- None names a physique, because no hair datum overrides the
            -- base `gender = NEUTER` — every style is in both of tg's
            -- lists. `bald` leads and draws nothing (hair.dm:152-154).
            {
                id = "hair",
                kind = "roster",
                rows = {
                    { id = "bald" },
                    { id = "afro", sprite = "hair_afro" },
                    { id = "afro2", sprite = "hair_afro2" },
                    { id = "afro_over_eyes", sprite = "hair_afro_over_eyes" },
                    { id = "afro_three_quarters", sprite = "hair_afro_three_quarters" },
                    { id = "allthefuzz", sprite = "hair_allthefuzz" },
                    { id = "ahoge", sprite = "hair_ahoge" },
                    { id = "anime_protagonist", sprite = "hair_anime_protagonist" },
                    { id = "balding", sprite = "hair_balding" },
                    { id = "bedhead", sprite = "hair_bedhead" },
                    { id = "bedhead2", sprite = "hair_bedhead2" },
                    { id = "bedhead3", sprite = "hair_bedhead3" },
                    { id = "bedhead4", sprite = "hair_bedhead4" },
                    { id = "long_bedhead", sprite = "hair_long_bedhead" },
                    { id = "shorter_long_bedhead", sprite = "hair_shorter_long_bedhead" },
                    { id = "beehive", sprite = "hair_beehive" },
                    { id = "beehive2", sprite = "hair_beehive2" },
                    { id = "bob", sprite = "hair_bob" },
                    { id = "bob2", sprite = "hair_bob2" },
                    { id = "bob3", sprite = "hair_bob3" },
                    { id = "bob4", sprite = "hair_bob4" },
                    { id = "bobcurl", sprite = "hair_bobcurl" },
                    { id = "bowlcut", sprite = "hair_bowlcut" },
                    { id = "bowlcut2", sprite = "hair_bowlcut2" },
                    { id = "bowlcut_over_eyes", sprite = "hair_bowlcut_over_eyes" },
                    { id = "braid_floorlength", sprite = "hair_braid_floorlength" },
                    { id = "braided", sprite = "hair_braided" },
                    { id = "braid_front", sprite = "hair_braid_front" },
                    { id = "braid_high", sprite = "hair_braid_high" },
                    { id = "braid_low", sprite = "hair_braid_low" },
                    { id = "braid_short", sprite = "hair_braid_short" },
                    { id = "braid_tail", sprite = "hair_braid_tail" },
                    { id = "bun", sprite = "hair_bun" },
                    { id = "bun2", sprite = "hair_bun2" },
                    { id = "bun3", sprite = "hair_bun3" },
                    { id = "bun_large", sprite = "hair_bun_large" },
                    { id = "manbun", sprite = "hair_manbun" },
                    { id = "bun_tight", sprite = "hair_bun_tight" },
                    { id = "business", sprite = "hair_business" },
                    { id = "business2", sprite = "hair_business2" },
                    { id = "business3", sprite = "hair_business3" },
                    { id = "business4", sprite = "hair_business4" },
                    { id = "chinbob", sprite = "hair_chinbob" },
                },
            },

            -- ...and `shaved`, which draws nothing (facial_hair.dm:158-161),
            -- plus tgstation's first 24 beards in `facial_hair.dm` minus
            -- the two that set `natural_spawn = FALSE` (facial_hair.dm:15,
            -- :60). Thirteen of its 38 remain, one line each.
            --
            -- Restricted by `physique`: tg's base facial datum is
            -- `gender = MALE` (facial_hair.dm:1-4), so only `Shaved` —
            -- which overrides it to NEUTER (:158-161) — can be rolled onto
            -- a body that is not `m`.
            {
                id = "facial_hair",
                kind = "roster",
                by = "physique",
                rows = {
                    { id = "shaved" },
                    { id = "abe", sprite = "facial_abe", when = "m" },
                    { id = "chinstrap", sprite = "facial_chinstrap", when = "m" },
                    { id = "dwarf", sprite = "facial_dwarf", when = "m" },
                    { id = "fullbeard", sprite = "facial_fullbeard", when = "m" },
                    { id = "cropped_fullbeard", sprite = "facial_cropped_fullbeard", when = "m" },
                    { id = "goatee", sprite = "facial_goatee", when = "m" },
                    { id = "hipster", sprite = "facial_hipster", when = "m" },
                    { id = "jensen", sprite = "facial_jensen", when = "m" },
                    { id = "neckbeard", sprite = "facial_neckbeard", when = "m" },
                    { id = "very_long", sprite = "facial_very_long", when = "m" },
                    { id = "muttonmus", sprite = "facial_muttonmus", when = "m" },
                    { id = "chinless", sprite = "facial_chinless", when = "m" },
                    { id = "moonshiner", sprite = "facial_moonshiner", when = "m" },
                    { id = "long", sprite = "facial_long", when = "m" },
                    { id = "volaju", sprite = "facial_volaju", when = "m" },
                    { id = "three_oclock", sprite = "facial_three_oclock", when = "m" },
                    { id = "five_oclock", sprite = "facial_five_oclock", when = "m" },
                    {
                        id = "five_oclock_mustache",
                        sprite = "facial_five_oclock_mustache",
                        when = "m",
                    },
                    { id = "seven_oclock", sprite = "facial_seven_oclock", when = "m" },
                    {
                        id = "seven_oclock_mustache",
                        sprite = "facial_seven_oclock_mustache",
                        when = "m",
                    },
                    { id = "mustache", sprite = "facial_mustache", when = "m" },
                    { id = "pencilstache", sprite = "facial_pencilstache", when = "m" },
                },
            },
        },

        -- Exact tg `randomize_human_normie` roll order (`facial_hair_color`
        -- inherits `hair_color` without drawing RNG).
        roll_order = { "physique", "eye_color", "skin_tone", "hair_color", "hair", "facial_hair" },

        -- One grayscale cell per part slot, multiplied by `parts_tint`. A
        -- `by` table is dimorphic: tg builds the chest and the head as
        -- `"human_[body_zone]_[m|f]"` and the limbs without a suffix
        -- (_bodyparts.dm:1308-1310). An arm's cell has its hand composited in
        -- (assets/sprites/47-human-looks.ron). No pelvis row, deliberately:
        -- tg's chest cell is the whole torso down to the legs, groin included.
        parts = {
            chest = { by = "physique", cells = { m = "body_chest_m", f = "body_chest_f" } },
            head = { by = "physique", cells = { m = "body_head_m", f = "body_head_f" } },
            l_arm = { cells = "body_l_arm" },
            r_arm = { cells = "body_r_arm" },
            l_leg = { cells = "body_l_leg" },
            r_leg = { cells = "body_r_leg" },
        },
        parts_tint = "skin_tone",

        -- Bottom-up draw stack. Chest leads (_bodyparts.dm); eyes
        -- (icons/mob/human/human_eyes.dmi, `_eyes.dm:305-377`), beard and
        -- hair ride the head so losing it drops all three
        -- (head_hair_and_lips.dm:47-175).
        stack = {
            { kind = "part", slot = "chest" },
            { kind = "part", slot = "head" },
            { kind = "part", slot = "l_arm" },
            { kind = "part", slot = "r_arm" },
            { kind = "part", slot = "l_leg" },
            { kind = "part", slot = "r_leg" },
            {
                kind = "cells",
                id = "eyes",
                host = "head",
                cells = { "eye_l", "eye_r" },
                tint = "eye_color",
            },
            {
                kind = "roster",
                id = "facial_hair",
                channel = "facial_hair",
                host = "head",
                tint = "facial_hair_color",
            },
            { kind = "roster", id = "hair", channel = "hair", host = "head", tint = "hair_color" },
        },
    },
}

-- What the lines MEAN (docs/BIOLOGY.md §3.4). Settled from the full set of
-- crossed thresholds: only STOP freezes and stops the body; HOLD names soft
-- crit while `incapacitated_while` holds it down.
local STOP = { dead = true, undone = true }
local HOLD = { crit = true }

if sim ~= nil then
    local map_boot = require("@lib/map_boot")
    local blood_identity = require("@lib/blood_identity")
    local blood_harmony = require("@lib/medical/blood_harmony")
    local breathing = require("@lib/breathing")
    local host_illness = require("@lib/medical/host_illness")
    local airborne = require("@lib/medical/airborne")
    local surgery = require("@lib/medical/surgery")
    local actor_access = require("@lib/access/actor_access")
    local body_drag = require("@lib/body_drag")
    local strip = require("@lib/strip")
    local piloting = require("@lib/remote/piloting")
    local climbing = require("@lib/climbing")
    local wading = require("@lib/wading")
    local fall = require("@lib/fall")
    local cadaver_stock = require("@lib/cadaver_stock")
    local crew_record = require("@lib/crew/crew_record")
    local afterlife = require("@lib/rounds/afterlife")
    local join_board = require("@lib/crew/join_board")
    host_illness.attach()
    local swim_timer = sim.define("timer", wading.SWIM_TIMER, { scope = "entity" })
    swim_timer:handle("timer.fire", { kind = "react" }, wading.on_timer_fire)
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    -- A spawn answers the spawned plan: cadaver_stock dresses chamber corpses and join_board settles crew claims.
    cadaver_stock.install(script_definition)
    join_board.install_body(script_definition)
    script_definition:handle("entity.spawn.done", { kind = "react" }, afterlife.on_body)
    -- A step pays the water it wades out of and a stagger's slowdown.
    script_definition:handle("move.cross", { kind = "contribute" }, function(ev: MoveCrossPayload)
        local answer = wading.on_cross(ev)
        local stagger_s = fall.stagger_step_add_s(ev.mover)
        if stagger_s == 0 then
            return answer
        end
        local wade = answer.move_cost
        local wade_add = if wade ~= nil then wade.add else 0
        return { move_cost = { add = wade_add + stagger_s } }
    end)
    -- A ground step is climbed onto, never walked up (lib/climbing.luau).
    script_definition:handle("move.cross", { kind = "veto" }, climbing.on_cross_veto)
    script_definition:handle("move.ledge_bump", { kind = "react", route = "bump" }, climbing.on_ledge_bump)
    script_definition:handle(
        "move.cross.done",
        { kind = "react" },
        function(ev: MoveCrossDonePayload): ()
            -- The seam transfer first: a wading fault must not strand a body.
            map_boot.on_cross_done(ev)
            wading.on_cross_done(ev)
            -- A walk refused at a ledge becomes the climb onto it.
            climbing.on_cross_done(ev)
        end
    )
    -- A fall runs no `move.cross`: its landing takes the seam and the swim.
    script_definition:handle(
        "motion.land.done",
        { kind = "react", route = "land" },
        function(ev: MotionLandDonePayload): ()
            map_boot.on_land_done(ev)
            wading.on_land_done(ev)
        end
    )
    script_definition:handle("interaction.drag", { kind = "replace", route = "drag" }, body_drag.on_drag)
    script_definition:handle(
        "interaction.act",
        { kind = "replace", route = "act" },
        function(ev: InteractionActPayload): boolean | { replaced: boolean }
            if ev.channel == "strip" then
                return strip.on_act(ev)
            end
            return surgery.on_choice_act(ev)
        end
    )
    script_definition:handle(
        "entity.transfer.done",
        { kind = "react", issued_by_me = true },
        function(ev: EntityTransferDonePayload): ()
            body_drag.on_transfer_done(ev)
            strip.on_transfer_done(ev)
        end
    )
    sim.handle("entity.location.changed", { kind = "react" }, strip.on_location_changed)
    script_definition:handle(
        "attack.swing",
        { kind = "replace", route = "attack" },
        function(ev: AttackSwingPayload)
            local implement: Handle? = if ev.implement ~= ev.actor then ev.implement else nil
            if piloting.on_attack_swing(ev.actor, ev.target, implement) then
                return true
            end
            if surgery.on_attack_swing(ev.actor, ev.target, implement) then
                return true
            end
            sim.message.send({
                recipient = ev.actor,
                message = sim.msg("lunatic/tfs:bodies.human.poke", {
                    target = ev.target.name or "",
                }),
            })
            sim.ledger.record({
                kind = "lunatic/tfs:poked",
                fields = { target = ev.target },
            })
            return true
        end
    )
    script_definition:handle(
        "interaction.use",
        {
            kind = "replace",
            route = "interact",
            hidden = "self-cauterize click when holding a heat source",
        },
        function(ev)
            if ev.actor ~= ev.subject then
                return { replaced = false }
            end
            if surgery.on_self_click(ev.actor) then
                return true
            end
            return { replaced = false }
        end
    )
    script_definition:handle("climb.done", { kind = "react" }, climbing.on_done)
    -- The body's carried access; a body plan added later binds the same handler.
    script_definition:handle("access.derive", { kind = "transform" }, actor_access.derive)
    script_definition:handle(
        "body.spawn.done",
        { kind = "react", route = "lifecycle" },
        function(ev: { body: Handle }): ()
            local assigned = blood_identity.stamp(ev.body)
            crew_record.record_body(ev.body, assigned)
            breathing.schedule(ev.body)
        end
    )
    -- Whether a body is awake and able to hold or start a tow. Physical
    -- pull breaks remain native; incapacitation policy lives here.
    local function can_pull(actor: Handle): boolean
        if actor.alive ~= true then
            return false
        end
        local snapshot = sim.body.read(actor)
        if snapshot == nil then
            return false
        end
        if snapshot.plan == "observer" or snapshot.plan == "room_observer" then
            return false
        end
        if not snapshot.controllable or not snapshot.animate then
            return false
        end
        for _, id in ipairs(snapshot.thresholds) do
            if STOP[id] or HOLD[id] or id == "unconscious" then
                return false
            end
        end
        return true
    end

    -- Incapacitated, unconscious, dead, and observer bodies cannot take hold
    -- of a tow. Global because `entity.pull` routes on the target prototype.
    sim.handle("entity.pull", { kind = "veto" }, function(ev: EntityPullPayload): { canceled: boolean }
        if ev.canceled then
            return { canceled = true }
        end
        return { canceled = not can_pull(ev.actor) }
    end)

    -- The body's own blood: topped up, drained to normal and paid for in
    -- oxygen once a metabolism pass, only while the body is animate.
    script_definition:handle(
        "mob.life",
        { kind = "react", route = "lifecycle" },
        function(ev: MobLifePayload): ()
            blood_harmony.on_life(ev)
            body_heat.on_life(ev)
            host_illness.on_life(ev)
            airborne.on_life(ev)
            wading.on_life(ev)
            if ev.entity.pulling ~= nil and not can_pull(ev.entity) then
                sim.pull.release({ puller = ev.entity })
            end
        end
    )
    script_definition:handle(
        "body.threshold.done",
        { kind = "react", route = "threshold" },
        function(ev)
            local body = ev.body
            local stop, hold, dead, undone = false, false, false, false
            local unconscious, deaf, mute, no_grip = false, false, false, false
            local snapshot = sim.body.read(body)
            if snapshot == nil then
                return
            end
            for _, id in snapshot.thresholds do
                if STOP[id] then
                    stop = true
                end
                if HOLD[id] then
                    hold = true
                end
                if id == "dead" then
                    dead = true
                elseif id == "undone" then
                    undone = true
                elseif id == "unconscious" then
                    unconscious = true
                elseif id == "deaf" then
                    deaf = true
                elseif id == "mute" then
                    mute = true
                elseif id == "no_grip" then
                    no_grip = true
                end
            end
            -- Crossing `dead` or `undone` latches `deceased` and arrests a
            -- seated heart (`band = { lo = 0, hi = 0 }`) without destroying it,
            -- leaving `organ.failing` strictly for genuinely ruined hearts.
            if (ev.edge == "dead" and dead) or (ev.edge == "undone" and undone) then
                if (snapshot.properties.deceased or 0) < 0.5 then
                    sim.body.set_property({ entity = body, property = "deceased", value = 1 })
                end
                local sockets = sim.sockets(body)
                local heart = if sockets ~= nil then sockets.heart else nil
                if heart ~= nil and heart.seated ~= false then
                    local has_arrested = false
                    for _, cond in heart.conditions do
                        if cond == "arrested" then
                            has_arrested = true
                            break
                        end
                    end
                    if not has_arrested then
                        sim.component.set_condition({
                            host = body,
                            selector = "heart",
                            condition = "arrested",
                            held = true,
                        })
                    end
                end
            end
            local drop_edge = ev.edge == "unconscious"
                or ev.edge == "no_grip"
                or ev.edge == "crit"
                or ev.edge == "dead"
                or ev.edge == "undone"
            if (stop or hold or unconscious or no_grip) and drop_edge then
                local at = body.tile
                if at ~= nil then
                    local rows = sim.inventory(body, { nested = false })
                    for i = 1, #rows do
                        local row = rows[i]
                        if row.location.kind == "hand" then
                            sim.entity.transfer({ entity = row.item, to = at, reason = "drop" })
                        end
                    end
                end
            end
            sim.body.set_facts({
                entity = body,
                facts = {
                    lens = if stop then "departed" else false,
                    animate = not stop,
                    controllable = not stop and not unconscious,
                    hearing = not stop and not unconscious and not deaf,
                    speech = not stop and not unconscious and not mute,
                    grasping = not stop and not unconscious and not no_grip,
                    label = if stop
                        then "Dead"
                        elseif hold then "Critical"
                        elseif unconscious then "Unconscious"
                        else "",
                },
            })
            if stop then
                breathing.on_body_stopped(body)
            end
            if (stop or hold or unconscious) and body.pulling ~= nil then
                sim.pull.release({ puller = body })
            end
            -- ...and then the crewman is told, once per life-line crossing.
            local recover_edge = ev.edge == "crit_clear"
                or ev.edge == "dead_clear"
                or ev.edge == "undone_clear"
            if ev.edge == "dead" or ev.edge == "undone" then
                sim.message.send({
                    recipient = body,
                    message = sim.msg("lunatic/tfs:bodies.human.you_have_died", {}),
                })
            elseif ev.edge == "crit" then
                sim.message.send({
                    recipient = body,
                    message = sim.msg("lunatic/tfs:bodies.human.you_black_out", {}),
                })
            elseif recover_edge and not stop and not hold and not unconscious then
                sim.message.send({
                    recipient = body,
                    message = sim.msg("lunatic/tfs:bodies.human.you_come_to", {}),
                })
            end
        end
    )
end

return content
