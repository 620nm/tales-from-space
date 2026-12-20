local physical_profiles = require("@lib/physical_profiles")
local action_rules = require("@lib/action_rules")
local cards = require("@lib/cards")

-- A deck of space-grade playing cards, and the first thing in this pack
-- that had to remember something the engine could not enumerate.
--
-- tg's `/obj/item/toy/cards/deck` (code/modules/cards/deck/deck.dm).
-- There, a deck holds a list of card objects and `shuffle_inplace`
-- reorders it (deck.dm:99-112). A list of objects is exactly what this
-- engine will not give content -- and should not: fifty-four entities
-- inside a thing nobody can see, minted at roundstart on every table on
-- the station, to model a fact that is one string.
--
-- SO THE DECK IS A STRING. `sim.field.set`/`sim.field.get` (docs/LUAU-API.md,
-- entity fields) keep one key on this item: `order`, the faces still in
-- it, top first, comma separated. The engine stores it, bounds it,
-- drops it with the deck and ledgers every change, and cannot read a
-- word of it. That is the whole of what a shuffle needs, and this file
-- is the caller that named the mechanism.
--
-- The order is generated on the FIRST deal: an unopened deck is in
-- no particular order until somebody opens it. `math.random` draws
-- from the round-seeded RNG, so two
-- servers replaying the same shift deal the same cards.
--
-- THE TWO VERBS ARE NOT TG'S BINDINGS, and the divergence is on
-- purpose. tg draws on a bare-handed click and shuffles on alt-click
-- while the deck is WIELDED in two hands (deck.dm:146-169). This deck
-- uses the ordinary self-use and held-use seams:
--   * interaction.use@self -- shuffle. The in-hand key, whose whole definition
--     is that "the only thing it can possibly act on is the item in
--     your own hand" (docs/LUAU-API.md). Squaring up a deck is that.
--   * interaction.use -- deal one card, face down, onto the tile you clicked.
--     tg deals into a hand or at a mob; pointing at the table is
--     better, and it is the only form this engine can express, since
--     `sim.give` does not exist yet (it is on the deferred list, and
--     this is a caller for it). Pointed AT A TABLE it is tg exactly --
--     `deck_act` draws a card and lays it on the table
--     (tables_racks.dm:375-384) -- so the deck deals rather than being
--     put down. Putting the deck itself down is the drop verb, which
--     is how everything else leaves a hand.
--
-- A card comes back BOTH ways round, because tg does:
--   * card in hand, deck under the cursor -- items/card.luau's
--     `interaction.use` recognizes the deck and writes `order` itself, which is
--     tg's `deck/item_interaction` (deck.dm:192-202);
--   * DECK in hand, card under the cursor -- this file's `interaction.use`
--     below, which is tg's `singlecard/item_interaction`: an unwielded
--     deck used on a card recycles the card rather than dealing onto
--     it (singlecard.dm:150-158). There is no wielding here, so the
--     deck always takes it back.
-- The second direction is what makes the gesture work with the card in
-- one hand and the deck in the other, whichever way round the player
-- happens to be holding them (sim/offhand.rs).
--
-- NOT PORTED, each because it needs something that does not exist:
-- card hands (an overlay stack on an item), the tarot/KOTAHI/Wiz-Off/
-- blank decks (four hundred more baked cells, and text on cards), the
-- card shoe, 52-card pickup on a throw (fifty-four spawns on one tile),
-- and the mood/memory events a finished game leaves behind.

-- The roster of faces, their atlas spelling, how a comma-separated
-- order is counted and how thick a deck of that many looks all come out
-- of `lib/cards.luau` -- one copy, read by this file and by
-- items/card.luau (docs/SCRIPTING.md 1.6).

-- A fresh deck, shuffled. Fisher-Yates over the roster, drawing from
-- the shift RNG so the shuffle is a fact about the round rather than
-- about the machine that ran it.
local function shuffled()
    local order = {}
    for i, face in cards.FACES do
        order[i] = cards.slug(face)
    end
    for i = #order, 2, -1 do
        local j = math.random(1, i)
        order[i], order[j] = order[j], order[i]
    end
    return table.concat(order, ",")
end

local ORDER_FIELD = "lunatic/tfs:order"
local PICTURE_FIELD = "lunatic/tfs:picture"

-- The deck's order, generating it if this is the first time anybody has
-- touched it. `nil` from sim.field.get means "nothing has been written here",
-- which for a deck means "still in the box".
local function order_of(self: Handle): string
    local order = sim.field.get(self, ORDER_FIELD)
    if order == nil then
        return shuffled()
    end
    assert(type(order) == "string", "deck order must be a string")
    return order
end

local content = {
    id = "card_deck",
    category = "leisure/cards",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.card_deck.name",
    name = "deck of cards",
    -- THE PICTURE FOLLOWS THE STRING, not a roster the engine keeps.
    --
    -- How thick a deck looks is a function of `order` -- a fifty-four
    -- entry shuffle the engine stores and cannot read -- so the four
    -- thicknesses were never four states the engine had any business
    -- minting, indexing and reporting. They are one more thing this
    -- file knows and the engine does not, which is what a script var
    -- is for. `base` is the picture a viewer draws until it is told
    -- otherwise (an unopened deck is whole), `var` names the key, and
    -- `states` is every cell the key may name so the bake can check
    -- each one exists. docs/CONTENT-SCHEMA.md §1.3.
    sprite = {
        base = "card_deck_full",
        field = "lunatic/tfs:picture",
        states = { "card_deck_full", "card_deck_half", "card_deck_low", "card_deck_empty" },
    },
    -- A click that NAMES a card is the deck's business rather than a
    -- pickup of the card -- tg's `interact_with_atom` half of the
    -- chain, and the flag that lets `interaction.use` below see an item target
    -- at all (docs/LUAU-API.md). Everything that is not a card still
    -- falls through, so a deck in hand never became a thing that
    -- swallows every click made while holding one.
    acts_on_items = true,
}

local deal_kinds: { action_rules.Selector } =
    { action_rules.kind("turf"), action_rules.kind("component"), action_rules.kind("machine") }
local deal_turfs: { action_rules.Selector } = {
    action_rules.fact("target.has_component", "floor_tiles"),
    action_rules.fact("target.has_component", "grid_cover"),
    action_rules.fact("target.has_component", "station_base"),
}
local deal_conditions: { action_rules.Selector } = { { any = deal_kinds }, { any = deal_turfs },
    { ["not"] = action_rules.fact("target.has_component", "wall") },
    { ["not"] = action_rules.fact("target.has_component", "reinforced_wall") } }
local deal_target: action_rules.Selector = { all = deal_conditions }

content.actions = {
    action_rules.primary("return_card", action_rules.fact("target.proto", "card")),
    action_rules.primary("deal", deal_target),
}
content.actions[#content.actions + 1] = action_rules.self_use("shuffle")

if sim ~= nil then
    sim.define("entity_field", ORDER_FIELD, {
        schema = { kind = "str", max_bytes = 2048 },
        replicate = "server",
    })
    -- The one key that is NOT the mod's private business: a picture is
    -- for whoever is looking at it, so it replicates to every session
    -- that can see the thing and to nobody else. The engine still reads
    -- nothing out of it -- it checks the string against the roster
    -- above and hands it to the viewers.
    sim.define("entity_field", PICTURE_FIELD, {
        schema = {
            kind = "enum",
            values = { "card_deck_full", "card_deck_half", "card_deck_low", "card_deck_empty" },
        },
        replicate = "sight",
    })
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    -- A card fed in from the deck's side joins the order only once it is
    -- spent (items/card.luau says why). `issued_by_me = true` routes our
    -- own consumes back to this deck's behavior, correlated by the token id.
    local next_return_id = 0
    local returns: { [number]: cards.CardReturn } = {}
    script_definition:handle(
        "item.consume.done",
        { kind = "react", issued_by_me = true },
        function(ev: ItemConsumeDonePayload)
            local id = ev.token
            if type(id) ~= "number" then
                return
            end
            local returned = returns[id]
            returns[id] = nil
            if returned ~= nil and ev.result == "done" then
                cards.slide_in(returned)
            end
        end
    )
    script_definition:handle("interaction.use", { kind = "replace", route = "self" }, function(ev)
        local self, user = ev.subject, ev.actor
        -- Shuffling an EMPTY deck is not magic and must not look like
        -- it: the cards are on the table, and gathering them is the
        -- players' job (each one clicked back in through card.luau).
        local order = order_of(self)
        if order == "" then
            sim.message.send({
                recipient = user,
                message = sim.msg("lunatic/tfs:items.card_deck.there_is_nothing_left_in", {}),
            })
            return true
        end
        -- Reshuffling what is LEFT, not restoring what was dealt. The
        -- roster is only the source of a fresh deck; a deck that has
        -- been dealt from is however many faces are still in the string.
        local held = {}
        for face in order:gmatch("[^,]+") do
            held[#held + 1] = face
        end
        for i = #held, 2, -1 do
            local j = math.random(1, i)
            held[i], held[j] = held[j], held[i]
        end
        sim.field.set({ entity = self, key = ORDER_FIELD, value = table.concat(held, ",") })
        sim.sound.play({ sound = "card_shuffle", at = user.tile })
        sim.message.send({
            recipient = user,
            message = sim.msg("lunatic/tfs:items.card_deck.you_shuffle_the_deck", {}),
        })
        return true
    end)
    script_definition:handle("interaction.use", { kind = "replace", route = "use" }, function(ev)
        local self, user, x, y, target = ev.subject, ev.actor, ev.at.x, ev.at.y, ev.claim
        -- A click that named a loose ITEM is not a deal: that is the
        -- pickup, or a card being fed back in through items/card.luau.
        -- Falling through rather than eating it keeps a deck from being
        -- a thing that swallows every click made while holding one.
        --
        -- A click that named a STRUCTURE is a deal, and it is tg's:
        -- clicking a table with a deck in hand draws the top card and
        -- puts it on the table (`deck_act` -> `table_place_act`,
        -- deck.dm via tables_racks.dm:375-384). It deals rather than
        -- putting the deck down because a handler that answers a click
        -- keeps it -- the engine's surface placement is the LAST thing
        -- a click can mean (docs/LUAU-API.md), which is exactly tg's
        -- order. Putting the DECK itself down is the drop verb, as it
        -- is for everything else in a hand.
        -- A click that named a CARD is tg's recycle, run from the
        -- deck's side: an unwielded deck used on a card puts the card
        -- back rather than dealing onto it
        -- (`singlecard/item_interaction`, singlecard.dm:150-158). It
        -- is the same act items/card.luau performs from the card's
        -- side, and it exists so the gesture works whichever hand is
        -- holding which -- a deck in the active hand and a card in the
        -- other reaches this handler, and the reverse reaches that one.
        if target ~= nil and target.kind == "item" then
            local card = target.entity
            if card.prototype ~= "card" then
                return { replaced = false }
            end
            -- The same two refusals the card's own handler keeps, for the
            -- same reason: tg's `insert` returns null past `card_limit`
            -- rather than growing the list (cards.dm:76-77), a deck
            -- nobody has dealt from is already whole (`nil` order), and
            -- an unbounded order would eventually meet a refused write
            -- with the card already eaten.
            local order = sim.field.get(self, ORDER_FIELD)
            if order == nil or cards.count(order) >= #cards.FACES then
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:lib.cards.deck_full", {}),
                })
                return true
            end
            local _, key = cards.read(card.state)
            -- The same spend and the same slide-in items/card.luau
            -- makes, so a card put back lands in the same place whichever
            -- way round the player did it. The engine does the hand
            -- slots and removal, so the card cannot survive as a dead
            -- handle in somebody's off hand.
            next_return_id += 1
            local token = next_return_id
            card:consume(token)
            returns[token] = { deck = self, key = key :: string, user = user, at = ev.at }
            return true
        end
        if target ~= nil and target.kind ~= "machine" and target.kind ~= "component" then
            return { replaced = false }
        end
        -- Somewhere a card can lie. The engine refuses a spawn onto
        -- anything else and refuses it SILENTLY, so this handler asks
        -- first: a deal that decremented the deck and produced no card
        -- would be a deck that eats itself against a wall. Same
        -- check-twice discipline as construction, one seam smaller.
        if not sim.has_component(x, y, "station_base")
            or sim.has_component(x, y, "wall")
            or sim.has_component(x, y, "reinforced_wall")
            or sim.has_component(x, y, "reinforcement") then
            sim.message.send({
                recipient = user,
                message = sim.msg("lunatic/tfs:items.card_deck.there_is_nowhere_there_to", {}),
            })
            return true
        end

        local order = order_of(self)
        if order == "" then
            sim.message.send({
                recipient = user,
                message = sim.msg("lunatic/tfs:items.card_deck.the_deck_is_empty", {}),
            })
            return true
        end
        -- The top card is the first entry, and the rest of the string
        -- is the rest of the deck. One read, one write, no round trip.
        local top, rest = order:match("^([^,]+),?(.*)$")
        assert(top and rest, "nonempty deck order must name a card")
        sim.field.set({ entity = self, key = ORDER_FIELD, value = rest })
        -- Face DOWN, which is how tg deals unless the dealer says
        -- otherwise (deck.dm:146-161, and `insert` forces it on the way
        -- in). The card that lands is a particular card and nobody can
        -- see which -- the identity is the appearance state, the
        -- picture is the back.
        --
        -- And WHERE it lands. A deal at something the player POINTED
        -- AT is placed on the pixel they pointed at -- tg reads the
        -- click's own `ICON_X`/`ICON_Y` for exactly this
        -- (`table_place_act`, tables_racks.dm:393-398) -- and naming an
        -- offset suppresses the type's mint-time scatter, so a hand
        -- dealt across a table is where the dealer put it.
        --
        -- A deal at bare deck keeps the scatter, and that is deliberate
        -- rather than an oversight: tg has no floor placement at all,
        -- so cards on the deck are this pack's own flavor, and a
        -- card that fell out of a hand should look like one.
        sim.entity.spawn({
            definition = "card",
            at = ev.at,
            initial = {
                state = "down_" .. top,
                -- Nil at bare deck: the click carried no pixel worth
                -- honoring there, and an absent offset is the ordinary
                -- scattered mint.
                offset = target ~= nil and ev.click_offset or nil,
            },
        })
        sim.field.set({
            entity = self,
            key = PICTURE_FIELD,
            value = cards.picture(cards.count(rest)),
        })
        sim.sound.play({ sound = "card_flip", at = ev.at })
        sim.message.send({
            recipient = user,
            message = sim.msg("lunatic/tfs:items.card_deck.you_deal_a_card", {}),
        })
        return true
    end)
end

return content
