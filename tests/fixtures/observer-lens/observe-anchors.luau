-- Wrap the observer sweep in the copied test pack only.
local handlers = {}

function handlers.attach(
    observe: any,
    sim: any,
    selected_viewer: any,
    clear_concealed: any,
    prior_join: any
): ()
    local production_on_second = observe.on_second
    function observe.on_second(ev: any): ()
        production_on_second(ev)
        selected_viewer.on_second(sim)
        clear_concealed.on_second(sim)
        prior_join.on_second(sim)
    end
end

return handlers
