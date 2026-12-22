-- What the hydraulic crusher is tuned to. The structure's `rig` block, its
-- handlers (`content/fixtures/process/crusher.luau`) and its spec all read these.
return table.freeze({
    SEAT = "load",
    IDLE = "idle",
    -- The running state: one play of it is one stroke.
    STRIKE = "strike",
    -- The painted cue at which the ram meets the bed.
    CONTACT_CUE = "strike",
    -- One whole stroke, in seconds. The art is drawn at 0.8, with contact a
    -- quarter of the way in; every frame stretches evenly.
    STROKE_SECONDS = 1.2,
    -- What is left of anything the ram lands on.
    SCRAP = "crushed_scrap",
    CONTACT_SOUND = "crusher_strike",
    SWITCH_SOUND = "switch_click",
    SPARKS = "lunatic/tfs:crusher_sparks",
})
