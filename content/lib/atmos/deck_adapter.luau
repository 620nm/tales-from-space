-- Shared construction of the one canonical fitting for all pipe and power layers.
local action_rules = require("@lib/action_rules")
local ui_label = require("@lib/ui_label")

local deck_adapter = {}

local COMPASS_FACING: { [string]: number } = {
    north = 1,
    south = 2,
    east = 4,
    west = 8,
}
table.freeze(COMPASS_FACING)

local function can_fit(user: Handle, at: TileAddress, kind: string): boolean
    if deck_adapter.installable(at, kind) then
        return true
    end
    sim.message.send({
        recipient = user,
        message = sim.msg("lunatic/tfs:lib.pipe.install_refused", {}),
    })
    return false
end

local function fit_after_delay(
    user: Handle,
    fitting: Handle,
    at: TileAddress,
    kind: string
): boolean
    if sim.do_after(user, 1.0, {}) == "interrupted" then
        sim.message.send({
            recipient = user,
            message = sim.msg("lunatic/tfs:lib.pipe.fitting_stopped", {}),
        })
        return true
    end
    if not can_fit(user, at, kind) then
        return true
    end
    deck_adapter.place(at, kind, deck_adapter.facing(user, at, nil), fitting)
    sim.sound.play({ sound = "ratchet", at = at })
    return true
end

local function handle_place(
    ev: InteractionUsePayload,
    kind: string,
    start_message: string
): boolean
    local fitting, user, at = ev.subject, ev.actor, ev.at
    if not can_fit(user, at, kind) then
        return true
    end
    sim.message.send({ recipient = user, message = sim.msg(start_message, {}) })
    sim.spawn_task(user, function()
        return fit_after_delay(user, fitting, at, kind)
    end)
    return true
end

function deck_adapter.facing(user: Handle, at: TileAddress, compass: string?): number
    if compass ~= nil then
        local explicit = COMPASS_FACING[compass]
        if explicit ~= nil then
            return explicit
        end
    end
    local builder = user.tile
    if builder == nil or builder.instance ~= at.instance or builder.z ~= at.z then
        return COMPASS_FACING.south
    end
    local dx, dy = builder.x - at.x, builder.y - at.y
    if dx == 0 and dy == -1 then
        return COMPASS_FACING.north
    elseif dx == 0 and dy == 1 then
        return COMPASS_FACING.south
    elseif dx == 1 and dy == 0 then
        return COMPASS_FACING.east
    elseif dx == -1 and dy == 0 then
        return COMPASS_FACING.west
    end
    return COMPASS_FACING.south
end

function deck_adapter.install_action(id: string): action_rules.Action
    local action = action_rules.primary(id, action_rules.exposed_deck("pipe"))
    action.refuse = {
        {
            when = {
                any = {
                    { ["not"] = action_rules.fact("target.conduit_installable", "power") },
                    action_rules.fact("target.placed_conduit", "pipe"),
                    action_rules.fact("target.placed_conduit", "power"),
                },
            },
            label = ui_label.pack("lunatic/tfs:lib.pipe.install_refused"),
        },
    }
    return action
end

function deck_adapter.installable(at: TileAddress, kind: string): boolean
    return sim.conduit_installable(at, "pipe", "l1", kind)
end

function deck_adapter.place(at: TileAddress, kind: string, facing: number, material: Handle?): ()
    local count = if material ~= nil then 1 else nil
    sim.conduit.place({
        at = at,
        conduit = "pipe",
        channel = "l1",
        kind = kind,
        facing = facing,
        material = material,
        count = count,
    })
end

function deck_adapter.attach(
    definition: Definition,
    kind: string,
    start_message: string
): ()
    definition:handle(
        "interaction.use",
        { kind = "replace", route = "use" },
        function(ev)
            return handle_place(ev, kind, start_message)
        end
    )
end

return table.freeze(deck_adapter)
