-- What a crewman looks like, and who is told (docs/LOOKS.md).
--
-- Four claims, none of which the engine can make on its own: the roll
-- is a function of the shift seed and the rosters this pack wrote, the
-- stack that reaches a viewer is the layers `content/bodies/human.luau`
-- names in the colors the roll landed on, posture crosses the wire
-- as a fact about a body rather than as a second picture, and each
-- hand's held picture carries the facings that hand draws behind in.

local WARD = [==[(
    name: "looks ward",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#####",
            ],
            structures: [(1, 1, "player_spawn"), (2, 1, "player_spawn"), (3, 1, "player_spawn")],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
    ],
)]==]

local function channel_text(value: unknown, label: string): string
    assert(type(value) == "string", label .. ": " .. tostring(value))
    return value
end

local function channel_colors(value: unknown, label: string): { string }
    assert(type(value) == "table", label .. ": " .. tostring(value))
    local out: { string } = {}
    for index, entry in ipairs(value :: { unknown }) do
        assert(
            type(entry) == "string",
            label .. "[" .. tostring(index) .. "]: " .. tostring(entry)
        )
        out[index] = entry
    end
    return out
end

-- ---------------------------------------------------------------
-- The roll is the seed's.
-- ---------------------------------------------------------------
t.world(WARD, 0)
local p = t.join()
t.tick()

local look = t.appearance(p)
assert(look ~= nil, "a plan that declares `looks` mints one on every body")
local physique = channel_text(look.physique, "a physique this file named")
assert(physique == "m" or physique == "f", "a physique this file named: " .. physique)
local skin_tone = channel_text(look.skin_tone, "a skin tone this file named")
assert(#skin_tone > 0, "a skin tone this file named")
local hair = channel_text(look.hair, "a hairstyle, `bald` included")
local facial_hair = channel_text(look.facial_hair, "and a beard, `shaved` included")
local hair_color = channel_text(look.hair_color, "colors are hexes")
assert(hair_color:match("^#%x%x%x%x%x%x$") ~= nil, "colors are hexes: " .. hair_color)
assert(
    channel_text(look.facial_hair_color, "facial hair color") == hair_color,
    "the beard takes the hair's color, as tg's randomizer does"
)
local eye_color = channel_colors(look.eye_color, "eye colors")
assert(#eye_color == 2, "two eye colors are rolled")
assert(eye_color[1]:match("^#%x%x%x%x%x%x$") ~= nil, "eye colors are hexes: " .. eye_color[1])
assert(eye_color[1] == eye_color[2], "and one roll colors both eyes")
-- A body that is not `m` can only be shaved: every beard in the roster
-- names `when = "m"` because tg's base facial datum is MALE.
if physique ~= "m" then
    assert(facial_hair == "shaved", "no beard is eligible for a body that is not `m`")
end

-- The SAME seed replays the same face...
t.world(WARD, 0)
local again = t.join()
t.tick()
local twice = assert(t.appearance(again))
assert(
    twice.physique == physique
        and twice.skin_tone == skin_tone
        and twice.hair == hair
        and twice.hair_color == hair_color,
    "the same seed rolls the same crewman"
)

-- ...and a different one does not. Comparing the whole face rather
-- than one field: any single roster can land on the same row twice.
t.world(WARD, 99)
local other = t.join()
t.tick()
local elsewhere = assert(t.appearance(other))
local elsewhere_eyes = channel_colors(elsewhere.eye_color, "other seed eye colors")
local same = elsewhere.physique == physique
    and elsewhere.skin_tone == skin_tone
    and elsewhere.hair == hair
    and elsewhere.facial_hair == facial_hair
    and elsewhere.hair_color == hair_color
    and elsewhere_eyes[1] == eye_color[1]
    and elsewhere_eyes[2] == eye_color[2]
assert(not same, "another seed rolls another crewman")

-- ---------------------------------------------------------------
-- What a SECOND player is told, which is the only honest place to
-- assert a picture: the world can compose it correctly and the wire
-- can still never carry it.
-- ---------------------------------------------------------------
t.world(WARD, 0)
local subject = t.join()
local watcher = t.join()
t.tick()
t.run_ticks(2)

local mine = assert(t.appearance(subject))
local mine_physique = channel_text(mine.physique, "subject physique")
local mine_eyes = channel_colors(mine.eye_color, "subject eye colors")
local mine_facial_hair = channel_text(mine.facial_hair, "this body declares facial hair")
local mine_facial_hair_color = channel_text(mine.facial_hair_color, "subject facial hair color")
local mine_hair = channel_text(mine.hair, "this body declares hair")
local mine_hair_color = channel_text(mine.hair_color, "subject hair color")
local seen = t.seen(watcher, subject)
assert(seen.posture == "standing", "the crewman is on his feet")

-- Six bodyparts, two eyes, optional facial hair and hair, then the kit.
local names = {}
for index, layer in ipairs(seen.layers) do
    names[index] = layer.sprite
end

assert(
    names[1] == "body_chest_" .. mine_physique,
    "the chest is the bottom layer, because the plan declares that slot first: " .. names[1]
)
assert(names[2] == "body_head_" .. mine_physique, "then the head")
assert(
    names[3] == "body_l_arm" and names[4] == "body_r_arm",
    "then the arms, which are not dimorphic"
)
assert(names[5] == "body_l_leg" and names[6] == "body_r_leg", "then the legs")
for index = 1, 6 do
    assert(
        seen.layers[index].color == seen.layers[1].color,
        "and every one of them takes the single skin tone"
    )
end

assert(names[7] == "eye_l" and names[8] == "eye_r", "the two eyes sit over the body")
assert(seen.layers[7].color == mine_eyes[1], "left eye in the color that was rolled")
assert(seen.layers[8].color == mine_eyes[2], "and the right in its own")

-- A roster's "none" row emits no layer; verify the rolled traits rather
-- than assuming a particular face survives unrelated random draws.
local next_layer = 9
if mine_facial_hair ~= "shaved" then
    assert(names[next_layer] == "facial_" .. mine_facial_hair, "the beard over the eyes")
    assert(seen.layers[next_layer].color == mine_facial_hair_color, "the rolled beard color")
    next_layer += 1
end
if mine_hair ~= "bald" then
    assert(names[next_layer] == "hair_" .. mine_hair, "the hair on top of the body")
    assert(seen.layers[next_layer].color == mine_hair_color, "the rolled hair color")
    next_layer += 1
end
assert(names[next_layer] == "worn_uniform_gray", "the uniform over the body")
assert(names[next_layer + 1] == "worn_backpack", "then the backpack")
assert(names[next_layer + 2] == "worn_breath_mask", "then the mask")
assert(#names == next_layer + 2, "only visible body and worn layers: " .. table.concat(names, " "))

-- ---------------------------------------------------------------
-- Posture is public, and it moves.
-- ---------------------------------------------------------------
t.rest(subject, true)
t.run_ticks(2)
assert(assert(t.body(subject)).posture == "lying", "the body went down")
assert(t.seen(watcher, subject).posture == "lying", "and the man standing next to him was told")
assert(
    #t.seen(watcher, subject).layers == #names,
    "the same layers, re-ranked: a crewman lying down is the same picture, turned"
)

t.rest(subject, false)
t.run_ticks(2)
assert(t.seen(watcher, subject).posture == "standing", "and back up again")

-- ---------------------------------------------------------------
-- The face rides the head. NOT ASSERTED here: nothing in this pack
-- takes a head off a living body — `content/operations/` has no
-- amputation — so the "lose the head, lose the hair" half of the rule
-- is proved in the engine, against a fixture plan whose parts can be
-- detached (`crates/lunatic-server/src/sim/tests/looks.rs`).
assert(assert(t.parts(subject)).head ~= nil, "the plan carries the part the face rides on")

-- ---------------------------------------------------------------
-- What a hand holds draws behind the body in the facings that hand
-- is on the far side: `held_behind` on the human's two hand parts.
-- ---------------------------------------------------------------
local HOLD = [==[(
    name: "looks hold",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#####",
            ],
            structures: [(1, 1, "player_spawn"), (3, 1, "player_spawn")],
            items: [(2, 1, "wrench"), (2, 1, "crowbar")],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
    ],
)]==]

t.world(HOLD, 0)
local holder = t.join()
local onlooker = t.join()
t.run_ticks(2)

local function pick(proto: string)
    t.click(holder, 2, 1, assert(t.target_at(holder, 2, 1, proto)))
    t.run_ticks(2)
end
pick("wrench")
t.swap_hands(holder)
t.run_ticks(1)
pick("crowbar")
t.run_ticks(2)

local held = t.hands(holder)
local left_sprite = "held_" .. assert(held[1], "an item in hand 1") .. "_l"
local right_sprite = "held_" .. assert(held[2], "an item in hand 2") .. "_r"

-- The facing words a layer reports, sorted, so the claim is the set.
local function facings(layer: SpecSeenLayer): string
    local words = table.clone(layer.behind_in)
    table.sort(words)
    return table.concat(words, ",")
end

local hold_seen = t.seen(onlooker, holder)
local hand_layers = 0
for _, layer in ipairs(hold_seen.layers) do
    if layer.sprite == left_sprite then
        assert(facings(layer) == "east,north", "the left hand's item hides facing north and east")
        hand_layers += 1
    elseif layer.sprite == right_sprite then
        assert(facings(layer) == "north,west", "the right hand's item hides facing north and west")
        hand_layers += 1
    else
        assert(#layer.behind_in == 0, "a body or worn layer never draws behind: " .. layer.sprite)
    end
end
assert(hand_layers == 2, "both held pictures reached the onlooker, each from its own hand")
