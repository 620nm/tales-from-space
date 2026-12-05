-- Attach the test-only observer probes to the copied pack's mode behavior.
local handlers = {}

function handlers.attach(
    observe: any,
    sim: any,
    selected_viewer: any,
    clear_concealed: any,
    prior_join: any
): ()
    local production_install = observe.install
    function observe.install(behavior: any): ()
        production_install(behavior)
        behavior:handle("clock.second", { kind = "react" }, function()
            selected_viewer.on_second(sim)
            clear_concealed.on_second(sim)
            prior_join.on_second(sim)
        end)
    end
end

return handlers
