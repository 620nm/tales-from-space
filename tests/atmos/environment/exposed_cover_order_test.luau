-- Cover artwork moves below disclosed infrastructure only when its own
-- conduit controls expose that artwork. The rows here are the player's
-- received composition delta, rather than the authoritative tile query.

local MAP = [==[(
    name: "exposed cover order",
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'f': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'm': (composition: (components: [(component: "station_base"), (component: "floor_tiles", controls: {"power": "open"})])),
        'r': (composition: (components: [(component: "station_base"), (component: "reinforcement")])),
        'g': (composition: (components: [(component: "station_base"), (component: "catwalk_floor_iron")])),
        'o': (composition: (components: [(component: "station_base"), (component: "catwalk_floor_iron_open")])),
        'p': (composition: (components: [(component: "station_base"), (component: "floor_tiles", controls: {"pipe": "open"})])),
        'd': (composition: (components: [(component: "station_base"), (component: "floor_tiles", color: Some("#414246"), controls: {"power": "open", "pipe": "open"})])),
        'c': (composition: (components: [(component: "station_base"), (component: "floor_tiles", color: Some("#414246"))])),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
    },
    levels: [
        (
            rows: [
                "##########",
                "#fmrgopdc#",
                "##########",
            ],
            structures: [(1, 1, "player_spawn")],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 7, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 8, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 8, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
            ],
        ),
    ],
    roof: [
        "..........",
        "..........",
        "..........",
    ],
)]==]

local POWER_CONDUIT = 0
local PIPE_CONDUIT = 1
local L1_CHANNEL = 0
local L3_CHANNEL = 2

local function row(rows: {SpecSeenCompositionRow}, sprite: string): SpecSeenCompositionRow?
    for _, received in ipairs(rows) do
        if received.sprite == sprite then return received end
    end
    return nil
end

local function conduit_row(rows: {SpecSeenCompositionRow}, conduit: number, channel: number): SpecSeenCompositionRow?
    for _, received in ipairs(rows) do
        if received.kind == "conduit" and received.conduit == conduit and received.channel == channel then
            return received
        end
    end
    return nil
end

local function starts_with(value: string, prefix: string): boolean
    return string.sub(value, 1, #prefix) == prefix
end

local function drawn(rows: {SpecSeenCompositionRow}, sprite: string, label: string): SpecSeenCompositionRow
    local received = assert(row(rows, sprite), label .. " sprite is received")
    assert(received.appearance, label .. " appearance is drawn")
    assert(received.pickable, label .. " row is pickable")
    return received
end

local function drawn_conduit(rows: {SpecSeenCompositionRow}, conduit: number, channel: number, prefix: string, label: string): SpecSeenCompositionRow
    local received = assert(conduit_row(rows, conduit, channel), label .. " row is received")
    assert(starts_with(received.sprite, prefix), label .. " has expected sprite")
    assert(received.appearance, label .. " appearance is drawn")
    assert(received.pickable, label .. " row is pickable")
    return received
end

local function ordered(rows: {SpecSeenCompositionRow})
    for index = 2, #rows do
        assert(rows[index - 1].visual_rank <= rows[index].visual_rank, "received rows follow bottom-up draw order")
    end
end

local function received(player: number, x: number, y: number): {SpecSeenCompositionRow}
    t.tick()
    return t.seen_composition(player, x, y)
end

t.world(MAP, 7)
local player = t.join()
t.tick()

-- A closed tiled cover shows its own art and discloses neither run.
local floor_closed = t.seen_composition(player, 1, 1)
drawn(floor_closed, "floor", "closed floor")
assert(conduit_row(floor_closed, POWER_CONDUIT, L1_CHANNEL) == nil, "a closed floor hides power")
assert(conduit_row(floor_closed, PIPE_CONDUIT, L3_CHANNEL) == nil, "a closed floor hides pipe")

-- One open control is enough to move the whole floor artwork and disclose
-- that conduit; the other conduit remains concealed by its own control.
local mixed = t.seen_composition(player, 2, 1)
local mixed_cover = drawn(mixed, "floor", "power-open floor")
local mixed_power = drawn_conduit(mixed, POWER_CONDUIT, L1_CHANNEL, "cable_l1_", "power-open cable")
assert(conduit_row(mixed, PIPE_CONDUIT, L3_CHANNEL) == nil, "mixed floor keeps pipe concealed")
assert(mixed_cover.visual_rank < mixed_power.visual_rank, "exposed cover is below power")

-- A closed reinforced cover keeps its sprite and conceals both conduits.
local reinforced_closed = t.seen_composition(player, 3, 1)
drawn(reinforced_closed, "reinforced_floor", "closed reinforcement")
assert(conduit_row(reinforced_closed, POWER_CONDUIT, L1_CHANNEL) == nil, "closed reinforcement hides power")
assert(conduit_row(reinforced_closed, PIPE_CONDUIT, L3_CHANNEL) == nil, "closed reinforcement hides pipe")

-- The opposite single-control path moves the same cover and discloses only
-- pipe, proving the last active control is not accidentally power-specific.
local pipe_mixed = t.seen_composition(player, 6, 1)
local pipe_cover = drawn(pipe_mixed, "floor", "pipe-open floor")
local pipe_row = drawn_conduit(pipe_mixed, PIPE_CONDUIT, L3_CHANNEL, "pipe_l3_", "pipe-open pipe")
assert(conduit_row(pipe_mixed, POWER_CONDUIT, L1_CHANNEL) == nil, "pipe-open floor keeps power concealed")
assert(pipe_cover.visual_rank < pipe_row.visual_rank, "pipe-open cover is below pipe")

-- An exposed dark tiled floor keeps its own sprite below both conduits and carries its tint.
local dark_exposed = t.seen_composition(player, 7, 1)
ordered(dark_exposed)
local dark_cover = drawn(dark_exposed, "floor", "exposed dark floor")
assert(dark_cover.color == "#414246", "exposed dark floor carries its tint")
local dark_seam = assert(row(dark_exposed, "floor_seam"), "exposed dark floor draws untinted seam")
assert(dark_seam.color == nil, "dark floor seam stays untinted")
assert(not dark_seam.pickable, "dark floor seam is not pickable")
local dark_pipe = drawn_conduit(dark_exposed, PIPE_CONDUIT, L3_CHANNEL, "pipe_l3_", "exposed dark floor pipe")
local dark_power = drawn_conduit(dark_exposed, POWER_CONDUIT, L1_CHANNEL, "cable_l1_", "exposed dark floor power")
assert(dark_cover.visual_rank < dark_pipe.visual_rank, "exposed dark floor is below pipe")
assert(dark_pipe.visual_rank < dark_power.visual_rank, "dark floor pipe is below power")

-- Closed and open catwalk floors disclose both runs beneath the cover layer;
-- closed iron catwalk floor adds its untinted woven grate overlay.
local catwalk_closed = t.seen_composition(player, 4, 1)
local catwalk_open = t.seen_composition(player, 5, 1)
ordered(catwalk_closed)
ordered(catwalk_open)
local catwalk_closed_cover = drawn(catwalk_closed, "catwalk_floor_iron", "closed catwalk floor")
local catwalk_closed_grate = assert(row(catwalk_closed, "catwalk_floor_grate"), "closed iron catwalk draws untinted grate")
assert(catwalk_closed_grate.color == nil, "closed iron catwalk grate stays untinted")
assert(not catwalk_closed_grate.pickable, "closed iron catwalk grate is not pickable")
local catwalk_open_cover = drawn(catwalk_open, "catwalk_floor_iron_open", "open catwalk floor")
assert(row(catwalk_open, "catwalk_floor_grate") == nil, "open iron catwalk omits closed grate overlay")
local catwalk_closed_pipe = drawn_conduit(catwalk_closed, PIPE_CONDUIT, L3_CHANNEL, "pipe_l3_", "closed catwalk pipe")
local catwalk_open_pipe = drawn_conduit(catwalk_open, PIPE_CONDUIT, L3_CHANNEL, "pipe_l3_", "open catwalk pipe")
local catwalk_closed_power = drawn_conduit(catwalk_closed, POWER_CONDUIT, L1_CHANNEL, "cable_l1_", "closed catwalk power")
local catwalk_open_power = drawn_conduit(catwalk_open, POWER_CONDUIT, L1_CHANNEL, "cable_l1_", "open catwalk power")
assert(catwalk_closed_cover.visual_rank > catwalk_closed_pipe.visual_rank, "closed catwalk cover stays above pipe")
assert(catwalk_closed_cover.visual_rank > catwalk_closed_power.visual_rank, "closed catwalk cover stays above power")
assert(catwalk_closed_pipe.visual_rank < catwalk_closed_power.visual_rank, "closed catwalk pipe stays below power")
assert(catwalk_open_cover.visual_rank == catwalk_closed_cover.visual_rank, "open catwalk frame keeps the cover layer")
assert(catwalk_open_pipe.visual_rank == catwalk_closed_pipe.visual_rank, "open catwalk pipe rank is unchanged")
assert(catwalk_open_power.visual_rank == catwalk_closed_power.visual_rank, "open catwalk power rank is unchanged")

-- A closed dark tiled floor preserves its tint, keeps its seam untinted, and conceals conduits.
local dark_closed = t.seen_composition(player, 8, 1)
local dark_closed_cover = drawn(dark_closed, "floor", "closed dark floor")
assert(dark_closed_cover.color == "#414246", "closed dark floor carries its tint")
local dark_closed_seam = assert(row(dark_closed, "floor_seam"), "closed dark floor draws untinted seam")
assert(dark_closed_seam.color == nil, "closed dark floor seam stays untinted")
assert(conduit_row(dark_closed, POWER_CONDUIT, L1_CHANNEL) == nil, "closed dark floor hides power")
assert(conduit_row(dark_closed, PIPE_CONDUIT, L3_CHANNEL) == nil, "closed dark floor hides pipe")

-- Closing and reopening reinforced_floor_exposed preserves conduit identities and ranks.
assert(t.set_composition(3, 1, "reinforced_floor_exposed"), "the exposed reinforcement preset applies")
local exposed_reinforcement = received(player, 3, 1)
ordered(exposed_reinforcement)
local reinforcement_cover = drawn(exposed_reinforcement, "reinforced_floor", "exposed reinforcement")
local reinforcement_pipe = drawn_conduit(exposed_reinforcement, PIPE_CONDUIT, L3_CHANNEL, "pipe_l3_", "exposed reinforcement pipe")
local reinforcement_power = drawn_conduit(exposed_reinforcement, POWER_CONDUIT, L1_CHANNEL, "cable_l1_", "exposed reinforcement power")
assert(reinforcement_cover.visual_rank < reinforcement_pipe.visual_rank, "exposed reinforcement is below pipe")
assert(reinforcement_pipe.visual_rank < reinforcement_power.visual_rank, "reinforcement pipe is below power")

assert(t.set_composition(3, 1, "reinforced_floor"), "the reinforcement closes again")
local closed_reinforcement = received(player, 3, 1)
assert(drawn(closed_reinforcement, "reinforced_floor", "closed-again reinforcement").visual_rank == drawn(reinforced_closed, "reinforced_floor", "initial reinforcement").visual_rank, "closing restores the original rank")
assert(conduit_row(closed_reinforcement, POWER_CONDUIT, L1_CHANNEL) == nil, "closing withdraws power")
assert(conduit_row(closed_reinforcement, PIPE_CONDUIT, L3_CHANNEL) == nil, "closing withdraws pipe")

assert(t.set_composition(3, 1, "reinforced_floor_exposed"), "the exposed reinforcement reopens")
local reopened = received(player, 3, 1)
ordered(reopened)
assert(drawn(reopened, "reinforced_floor", "reopened reinforcement").visual_rank == reinforcement_cover.visual_rank, "reopening restores the lowered rank")
local reopened_pipe = drawn_conduit(reopened, PIPE_CONDUIT, L3_CHANNEL, "pipe_l3_", "reopened pipe")
local reopened_power = drawn_conduit(reopened, POWER_CONDUIT, L1_CHANNEL, "cable_l1_", "reopened power")
assert(reopened_pipe.sprite == reinforcement_pipe.sprite and reopened_pipe.instance == reinforcement_pipe.instance, "reopening preserves pipe identity and artwork")
assert(reopened_power.sprite == reinforcement_power.sprite and reopened_power.instance == reinforcement_power.instance, "reopening preserves cable identity and artwork")

-- Closing the exposed dark floor with the base floor preset withdraws conduits and clears the tint.
assert(t.set_composition(7, 1, "floor"), "the floor closes the exposed dark tile")
local closed_dark = received(player, 7, 1)
assert(drawn(closed_dark, "floor", "closed-again floor").color == nil, "base floor preset clears custom tint")
assert(drawn(closed_dark, "floor", "closed-again floor").visual_rank == drawn(floor_closed, "floor", "initial floor").visual_rank, "closing restores the original rank")
assert(conduit_row(closed_dark, POWER_CONDUIT, L1_CHANNEL) == nil, "closing withdraws power")
assert(conduit_row(closed_dark, PIPE_CONDUIT, L3_CHANNEL) == nil, "closing withdraws pipe")
