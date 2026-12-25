-- Where someone whose body was destroyed goes on looking from. A corpse keeps
-- its own eyes (the `departed` lens); a gibbed body leaves none, and without a
-- camera the screen would freeze on what it showed before the blow. The engine
-- asks for one in the same step (its docs/rounds/camera.md).
local death_view = {}

-- Player key to tile, from the gibbing until that ask, and no longer. A gibbing
-- that is rolled back leaves its body, so nobody asks.
local left_at: { [string]: TileAddress } = {}

type Destroyed = (mind: Mind, at: TileAddress, epitaph: string?) -> ()
type LastSeen = (mind: Mind) -> TileAddress?
local on_destroyed: Destroyed? = nil
local last_seen: LastSeen? = nil

-- `afterlife.luau` listens here: it needs the map markers, and so cannot be
-- required from where bodies are destroyed.
function death_view.listen(destroyed: Destroyed, seen: LastSeen): ()
    on_destroyed, last_seen = destroyed, seen
end

-- The next look of the person in `mind` is from `at`.
function death_view.look_from(mind: Mind, at: TileAddress?): ()
    local player = mind.player
    if player and at then
        left_at[player.key] = at
    end
end

-- The person in `mind` dies here and will look on from `at`. `epitaph` is the
-- message that says by what, if anybody knows.
function death_view.leave(mind: Mind, at: TileAddress, epitaph: string?): ()
    death_view.look_from(mind, at)
    if on_destroyed then
        on_destroyed(mind, at, epitaph)
    end
end

-- Everyone else without a body waits in the lobby or steers a staff camera.
function death_view.answer(ev: RoundCameraPayload): { at: TileAddress?, declined: boolean? }
    local player = ev.mind.player
    local at = if player then left_at[player.key] else nil
    if player then
        left_at[player.key] = nil
    end
    if not at and last_seen then
        at = last_seen(ev.mind)
    end
    return if at and ev.reason == "lost_body" then { at = at } else { declined = true }
end

function death_view.install(behavior: Definition): ()
    behavior:handle("round.camera", { kind = "transform", route = "lifecycle" }, death_view.answer)
end

return table.freeze(death_view)
