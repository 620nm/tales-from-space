-- A closed catwalk floor discloses its runs through the grate while denying tool access;
-- an open catwalk floor exposes both runs for tooling.
local conduit_channels = require("@helpers/conduit_channels")

local BENCH = [==[(
    name: "Protective grid",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'g': (composition: (components: [(component: "station_base")%s])),
    },
    levels: [
        (
            rows: ["#####", "#.g.#", "#...#", "#####"],
            structures: [(2, 2, "player_spawn")],
            items: [(1, 2, "wirecutters"), (3, 2, "wrench")],
            conduits: [
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
            ],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
        ".....",
    ],
)]==]

local function bench(cover: string): number
    t.world(string.format(BENCH, cover), 7)
    local player = t.join()
    t.tick()
    return player
end

local function take(player: number, conduit: string)
    local x = if conduit == "power" then 1 else 3
    local item = if conduit == "power" then "wirecutters" else "wrench"
    t.click(player, x, 2, assert(t.target_at(player, x, 2, item)))
    t.run_ticks(2)
    assert(t.hands(player).held == item)
end

for _, conduit in { "power", "pipe" } do
    local channel = if conduit == "power" then "l1" else "l3"
    local player = bench(', (component: "catwalk_floor_iron")')
    take(player, conduit)
    local instance = assert(t.conduit_instance(2, 1, conduit, channel))
    assert(t.examine_conduit(player, 2, 1, instance), "the run remains examinable through the grate")
    assert(not t.conduit_exposed(2, 1, conduit), "a closed catwalk floor denies tools")
    local action = if conduit == "power" then "cut_cable" else "unfasten_pipe"
    for _, hint in t.action_hints(player, conduit_channels.target(2, 1, conduit, channel, instance)) do
        assert(hint.id ~= action, "a named disclosed run offers no forbidden tool action")
    end
    t.click_conduit(player, 2, 1, instance)
    t.run_seconds(1.5)
    assert(t.conduit_instance(2, 1, conduit, channel) == instance, "a click through the closed catwalk preserves the run")
    assert(#t.ledger_rows("ConduitRemoved") == 0, "the refused click records no removal")
end

for _, conduit in { "power", "pipe" } do
    local channel = if conduit == "power" then "l1" else "l3"
    local player = bench(', (component: "catwalk_floor_iron_open")')
    take(player, conduit)
    local instance = assert(t.conduit_instance(2, 1, conduit, channel))
    assert(t.examine_conduit(player, 2, 1, instance), "the run remains examinable through the open frame")
    assert(t.conduit_exposed(2, 1, conduit), "an open catwalk floor exposes conduits to tools")
    t.click_conduit(player, 2, 1, instance)
    t.run_seconds(1.5)
    assert(t.conduit_instance(2, 1, conduit, channel) == nil, "tooling works through an open catwalk floor")
end

-- A tool already in progress revalidates the newly installed cover.
for _, conduit in ipairs({ "power", "pipe" }) do
    local channel = if conduit == "power" then "l1" else "l3"
    local player = bench("")
    take(player, conduit)
    local instance = assert(t.conduit_instance(2, 1, conduit, channel))
    assert(t.conduit_exposed(2, 1, conduit), "the bare base permits the initial tool action")
    local other_conduit = if conduit == "power" then "pipe" else "power"
    local other_channel = if conduit == "power" then "l3" else "l1"
    local other = assert(t.conduit_instance(2, 1, other_conduit, other_channel))
    local action = if conduit == "power" then "cut_cable" else "unfasten_pipe"
    for _, hint in ipairs(t.action_hints(
        player,
        conduit_channels.target(2, 1, other_conduit, other_channel, other)
    )) do
        assert(hint.id ~= action, "the tool does not claim another conduit sharing its tile")
    end
    local starts_before = #t.ledger_rows("DoAfterStarted")
    t.click_conduit(player, 2, 1, other)
    t.run_seconds(1.5)
    assert(t.conduit_instance(2, 1, other_conduit, other_channel) == other,
        "the exact wrong-conduit target remains untouched")
    assert(#t.ledger_rows("ConduitRemoved") == 0, "the wrong-conduit click performs no removal")
    assert(#t.ledger_rows("DoAfterStarted") == starts_before, "the wrong-conduit click starts no tool work")
    t.click_conduit(player, 2, 1, instance)
    t.run_ticks(2)
    assert(#t.ledger_rows("DoAfterStarted") == starts_before + 1, "the correct tool starts before the cover is installed")
    assert(t.set_composition(2, 1, "catwalk_floor"), "the closed catwalk floor is the changed precondition")
    t.run_seconds(1.5)
    assert(t.conduit_instance(2, 1, conduit, channel) == instance, "completion rechecks the catwalk floor's access policy")
    assert(#t.ledger_rows("ConduitRemoved") == 0, "the interrupted tool records no removal")
end

-- A solid wall conceals both conduits, even when their identities are named.
for _, conduit in ipairs({ "power", "pipe" }) do
    local channel = if conduit == "power" then "l1" else "l3"
    local player = bench(', (component: "wall")')
    take(player, conduit)
    local instance = assert(t.conduit_instance(2, 1, conduit, channel))
    assert(not t.conduit_exposed(2, 1, conduit), "a wall closes access to its buried run")
    assert(
        #t.action_hints(player, conduit_channels.target(2, 1, conduit, channel, instance)) == 0,
        "a named concealed run discloses no actions"
    )
    local examined, result = pcall(function() return t.examine_conduit(player, 2, 1, instance) end)
    assert(not examined or result == nil, "a wall discloses no conduit examination")
    local clicked = pcall(function() t.click_conduit(player, 2, 1, instance) end)
    assert(not clicked, "the observed picture cannot target a conduit through a wall")
    t.run_seconds(1.5)
    assert(t.conduit_instance(2, 1, conduit, channel) == instance, "the concealed run stays installed")
end
