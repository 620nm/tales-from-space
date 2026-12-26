local closet = require("@lib/closets/closet")
local freezer_watch = require("@lib/closets/freezer_watch")

local content = { id = "closets" }
if sim ~= nil then
    local watch_timer = sim.define("timer", freezer_watch.WATCH_TIMER, { scope = "entity" })
    watch_timer:handle("timer.fire", { kind = "react" }, freezer_watch.on_timer_fire)
    local prune_timer = sim.define("timer", freezer_watch.PRUNE_TIMER, { scope = "round" })
    prune_timer:handle("timer.fire", { kind = "react" }, freezer_watch.on_timer_fire)

    -- Focused specs place this helper for external removal and occupied-dump races.
    local fixture_removal_tool = "lunatic/tfs:closet_cut_test_remover"
    sim.define("item", fixture_removal_tool, {
        name = "closet cut test remover",
        sprite = "welder",
        visual_layer = "item",
        entity_class = "carried",
    })
    closet.attach("crate", {
        secure_variants = { ["crate.secure"] = true },
        fixture_removal_tool = fixture_removal_tool,
    })
    closet.attach("freezer", {
        on_close_done = freezer_watch.on_close_done,
        on_open_done = freezer_watch.on_open_done,
        on_despawn_done = freezer_watch.on_despawn,
    })
    closet.attach("locker", {})
end
return content
