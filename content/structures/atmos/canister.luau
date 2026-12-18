local anchorable = require("@lib/anchorable")
local phase_flush_policy = require("@lib/matter/phase_flush_policy")
local vessel_panel = require("@lib/vessel_panel")

local wrench_anchor, wrench_unanchor = anchorable.pair({
    sound = "smash",
    -- The socket, and nothing else.
    over = "fitting",
    anchor = { done = "You fasten the canister to the port." },
    unanchor = { done = "You unfasten the canister from the port." },
})

-- A canister is PORTABLE, and that is the whole of what this file
-- says (tg's portable/canister.dm: `/obj/machinery/portable_atmospherics`
-- starts unanchored, and a wrench fastens it to a connector port).
--
-- What the engine keeps is the gas: 2000 L of premix, the release
-- setpoint, and the tg release arithmetic that charges the run under it
-- (sim/vents.rs). What lives here is everything a player can see and
-- decide -- that it fastens to a port, that a wrench does it both ways,
-- and what it says while it happens.
--
-- The port is a real thing, and it is the ONLY thing this fastens to:
-- tg's connector is a pipe fitting that must itself be wrenched onto a
-- run before it hosts anything (structures/connector_port.luau), so
-- plumbing a canister in is two decisions, not one. A wrench swung at a
-- canister standing on bare deck -- or on a bare distribution main with
-- no socket on it -- does nothing, which is tg's "Nothing happens."
--
-- It takes NO TIME either way. tg's `wrench_act` on a portable atmos
-- device has no do_after anywhere in it: you fasten it, or you take it
-- off, and the ratchet is the whole ceremony. Laying the port is the
-- slow work; putting a bottle on the socket is not. `secs` omitted is
-- the schema's instant, and an instant step raises no progress bar.
--
-- An unfastened canister with an open valve does not stop releasing: it
-- fills the ROOM instead (tg's `location.return_air()`). That is why
-- shoving a live one somewhere it should not be is a decision.
return {
    id = "canister",
    entity_class = "installed",
    -- Large and portable, so it draws over items: tg's own layer for
    -- one, ABOVE_OBJ_LAYER (portable_atmospherics.dm:10).
    visual_layer = "large_object",
    name_label = "lunatic/tfs:entity.canister.name",
    name = "canister",
    sprite = "canister",
    -- The shell is GRAYSCALE art with a color multiplied over it, the
    -- way tg draws every canister (`greyscale_config`, canister.dm) --
    -- so one baked picture is every canister on the station and a
    -- placement may say which one it is. This is tg's own
    -- `greyscale_colors` for a premixed-air bottle, "#c6c0b5", which is
    -- also what the atlas bakes the cell's default at
    -- (assets/sprites/21-atmos-thermal-room-and-canisters.ron): a
    -- canister nobody has painted looks exactly as it always did.
    --
    -- A MAP may name another per placement (`color` in the property
    -- sheet), which is how a rack of bottles reads as oxygen, nitrogen
    -- and plasma at a glance instead of as three identical drums.
    color = "#C6C0B5",
    script = "canister",
    properties = vessel_panel.canister_properties(false),
    actions = phase_flush_policy.append_actions(
        { vessel_panel.open_action() },
        phase_flush_policy.container_actions(
            phase_flush_policy.refuse_broken("lunatic/tfs:structures.canister.broken_flush_refusal")
        )
    ),
    sounds = { open = "hiss", toggle = "click" },
    -- Claims the canister MECHANISM: the gas, the release arithmetic
    -- and the gauge are per-pass engine work, so the engine keeps a
    -- component for them and this file says which entry gets one
    -- (docs/CONSTRUCTION.md, "the structure half"). Everything a player
    -- sees or decides is below.
    --
    -- It arrives EMPTY with the valve shut. What is in a bottle is a
    -- fact about the station, so a map says it per placement --
    -- `{ "blend": "canister_air", "open": true }` -- rather than tg's
    -- twenty pre-charged subtypes.
    fixture = "Canister",
    -- tg's portable canister: a 2000 L mixture (`volume`, canister.dm),
    -- rated to 90 atm (`maximum_pressure`, canister.dm:30), its regulator
    -- at CAN_DEFAULT_RELEASE_PRESSURE (canister.dm:2) and turned between
    -- CAN_MIN/MAX_RELEASE_PRESSURE (atmos_machinery.dm:89,91).
    canister = {
        volume_l = 2000,
        rated_kpa = 90 * 101.325,
        release_kpa = 101.325,
        release_min_kpa = 0.1 * 101.325,
        release_max_kpa = 25 * 101.325,
        -- tg's `get_pressure_state` bands (canister.dm): 10 kPa, 5/10/40 atm.
        gauge = {
            overlay = "canister_lights",
            below_band = "empty",
            bands = {
                { at = 10.0, sprite = "canister_g0", band = "nearly_empty" },
                { at = 5 * 101.325, sprite = "canister_g1", band = "low" },
                { at = 10 * 101.325, sprite = "canister_g2", band = "holding" },
                { at = 40 * 101.325, sprite = "canister_g3", band = "full" },
            },
        },
    },
    occupancy = { "structure" },
    state_occupancy = { broken = {} },
    -- A loose canister is a 50 kg brace-sized object for impulse exchange.
    motion_response = {
        mass = 50.0,
        restitution = 0.1,
        friction = 0.8,
        half_extent = 0.45,
        public_contacts = true,
    },
    -- Fastened first, so a mapper who draws a canister on a port gets
    -- one that is feeding the run at roundstart.
    states = { "anchored", "displaced", "broken" },
    -- Nothing holds a loose canister down, so a walker can shove it, a
    -- crewman can take hold of it and drag it, and a decompression can
    -- take it away -- with its air, every time.
    --
    -- No `drag_slowdown`, deliberately: tg's
    -- `/obj/machinery/portable_atmospherics` sets none, so wheeling a
    -- bottle down the hall costs a tg crewman nothing and costs one
    -- here nothing either. Closets and flatpacks are what that field is
    -- for, and neither exists yet.
    -- A broken one is walkable and loose: `canister_break` sets `density =
    -- FALSE` (canister.dm:488), and a split shell nobody bolted down
    -- is a thing the wind is welcome to take.
    loose = { "displaced", "broken" },
    -- tg's `can-connector`, which a canister wears for exactly as long
    -- as `connected_port` is set: you can tell across the room whether
    -- the supply is actually plumbed in.
    state_sprites = {
        anchored = "canister_connected",
        displaced = "canister",
        -- tg's own `broken` overlay over the shell (canister.dm:361),
        -- baked into one picture because the canister's overlay slot
        -- is spoken for by the gauge (21-atmos-thermal-room-and-
        -- canisters.ron says the same thing about `can-connector`).
        broken = "canister_broken",
    },
    -- WHAT HAPPENS WHEN SOMEBODY FILLS ONE PAST WHAT IT IS RATED TO.
    -- tg's portable-atmospherics ladder, verbatim: 500 000 kPa on the
    -- sticker (`pressure_limit`, code/modules/atmospherics/machinery/
    -- portable/portable_atmospherics.dm:32), rolled up to 20% higher
    -- per bottle at spawn so two off the same line do not go at the
    -- same breath (`pressure_limit * (1 + 0.2 * rand())`,
    -- portable/canister.dm:73-74); past it, damage of
    -- `clamp(pressure / limit, 5, 50)` per pass (`take_atmos_damage`,
    -- portable_atmospherics.dm:147,153).
    --
    -- 300 integrity, and at 40% of it the thing gives (canister.dm:
    -- 17-18). A canister does NOT leak and it does NOT explode: it
    -- hands over everything it is holding at once, stops being solid,
    -- and stands there wearing its broken picture (`canister_break`,
    -- canister.dm:479-496). That is the whole of it in tg and the
    -- whole of it here -- the most dangerous thing on the station
    -- fails by emptying itself into the room you are standing in,
    -- which is quite dangerous enough.
    --
    -- There is no way back. tg repairs one with a welder
    -- (portable_atmospherics.dm's welder act); a repair verb is a
    -- construction step nobody has authored yet, so a broken canister
    -- stays broken for the shift and the transitions below leave it
    -- alone -- a wrench on a split shell fastens nothing.
    failure = {
        integrity = 300,
        break_at = 0.4,
        limit_kpa = 500000,
        jitter = 0.2,
        damage_min = 5,
        damage_max = 50,
        on_break = "dump",
        broken_state = "broken",
        -- tg's own noise for it (`playsound(src.loc,
        -- 'sound/effects/spray.ogg', 10, TRUE, -3)`, canister.dm:489).
        sound = "spray",
        message = "lunatic/tfs:structures.canister.split",
    },
    transitions = {
        wrench_unanchor,
        wrench_anchor,
    },
}
