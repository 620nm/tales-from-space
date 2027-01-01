-- Admission reads live values. Both modes start the clock with the length
-- selected for this round, leaving warning and grace policy to the mode.
return {
    {
        key = "lunatic/tfs:shift_minutes",
        type = "integer",
        default = 60,
        check = { min = 1, max = 1440 },
        apply = "next_round",
        description = "Length of a shift in minutes, from 1 to 1440.",
    },
    {
        key = "lunatic/tfs:population_limit",
        type = "integer",
        default = 0,
        check = { min = 0 },
        apply = "now",
        description = "Maximum number of connected and reserved profiles. Zero means unlimited.",
    },
    {
        key = "lunatic/tfs:join_policy",
        type = "choice",
        choices = { "open", "allowlist", "closed" },
        default = "open",
        apply = "now",
        description = "Admit anyone, only profiles in allowed_profiles, or only server owners.",
    },
    {
        key = "lunatic/tfs:allowed_profiles",
        type = "list",
        items = "text",
        default = {},
        apply = "now",
        description = "Exact profile keys for the allowlist, each pk_ followed by 64 lowercase hex digits.",
    },
    {
        key = "lunatic/tfs:welcome_text",
        type = "text",
        default = "",
        -- The argument and its catalog rendering both count toward the 2 KiB notification limit.
        check = { pattern = [[^([^\s\p{Cc}\p{Cf}][^\p{Cc}\p{Cf}\p{Zl}\p{Zp}]{0,159})?$]] },
        apply = "now",
        description = "Private welcome on each connection. Use one line of up to 160 characters or leave empty.",
    },
}
