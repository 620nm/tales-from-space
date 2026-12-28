-- WHAT A DEVICE-NETWORK BOX SAYS ABOUT ITSELF, in one place.
--
-- The access point and the router are the same object twice over: both
-- take their address out of a card in a socket, both draw the same
-- native panel with every row on it that a player can act on
-- (docs/TGUI.md, the `link` module), and both owe a crewman who walks
-- up and touches one a plain sentence about what it is doing. That
-- sentence is the only part of either that is content, and it would
-- otherwise be spelled twice in two roster files -- which is what this
-- directory exists to prevent (AGENTS.md).
--
-- THE PANEL SAYS IT IN ENGINE WORDS. `sim.link_state` answers with
-- `online`, `unbound`, `suspended` -- a closed roster the ledger and
-- the window share, so a word read off a screen is the word a
-- reconstruction reads off the log (docs/DEVICES.md §4). None of those
-- is a sentence anybody says out loud, and turning them into ones is a
-- pack's job and not an engine's.
--
-- A SHUT PANEL SAYS NOTHING ABOUT THE NETWORK BEHIND IT, and neither
-- does this. What a lock protects is the ROSTER -- a list of what is
-- joined to a network is worth something to whoever is standing at a
-- rival's rack -- so a locked node reports that it is locked and stops.
-- Printing the member count past a shut lock would be this pack walking
-- around the engine's own rule (docs/DEVICES.md §8), which is worse
-- than having no line at all.
local device_link = {}

-- The latch a box with no network locks by.
device_link.LOCK = "locked"

-- Whether `box`'s own lock is shut: its network lock, else its latch.
-- A supplied link must be this box's reading from the same handler.
function device_link.locked(box: Handle, sampled: LinkState?): boolean
    local link = sampled or sim.link_state(box)
    if link ~= nil and link.locked ~= nil then
        return link.locked
    end
    local latches = sim.latch.of(box)
    return latches ~= nil and latches[device_link.LOCK] == true
end

-- Device class declarations live with their prototypes; the link contract
-- is in the engine's docs/content-schema/link.md.

-- One sentence about `node`, called what the file calling this calls
-- it. `noun` is the pack's word for the box itself ("access point");
-- `member` is its word for one of the things it holds, because a hub
-- carries devices and a root carries hubs and neither is the other.
--
-- Returns nil for a thing on no network at all, which for a socketed
-- box means its socket is empty -- the caller says so in its own words,
-- because "there is no card in it" is a different sentence from every
-- one below.
function device_link.line(node: Handle, noun: string, member: string): Message?
    local state = sim.link_state(node)
    if state == nil then
        return nil
    end
    -- WHAT OPENS IT IS NOT SOMETHING THIS CAN KNOW. A lock's key is the
    -- placement's own `access` word, so one box wants a requirement and the
    -- one beside it -- screwed together by hand, keyed by nothing --
    -- opens for whoever is standing at it (docs/DEVICES.md §8). The
    -- surface answers `locked` either way and offers no way to tell,
    -- so the line says the one thing that is true of both.
    if state.locked then
        return sim.msg("lunatic/tfs:lib.device_link.locked", { noun = noun })
    end
    if state.suspended then
        return sim.msg("lunatic/tfs:lib.device_link.suspended", { noun = noun })
    end
    local held = state.members or 0
    if held == 0 then
        return sim.msg("lunatic/tfs:lib.device_link.bare", { noun = noun })
    end
    if held == 1 then
        return sim.msg("lunatic/tfs:lib.device_link.one", { noun = noun, member = member })
    end
    return sim.msg("lunatic/tfs:lib.device_link.many", {
        noun = noun,
        member = member,
        held = held,
    })
end

return device_link
