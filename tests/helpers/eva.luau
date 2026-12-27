-- Free Build issues a mask. Put on the suit and open the supply together
-- so a pad full of people is ready before the first scheduled departure.
local eva = {}

function eva.suit_up(crew: { number }): ()
    t.run_ticks(2)
    for _, player in crew do
        assert(t.worn(player).mask == "breath_mask")
        t.give(player, "eva_suit")
        t.equip(player)
    end
    t.run_ticks(2)
    for _, player in crew do
        assert(t.worn(player).suit == "eva_suit")
        t.give(player, "oxygen_tank")
        t.use_self(player)
    end
    t.run_ticks(2)
    for _, player in crew do
        assert(assert(t.vitals(player)).tank, "the valve is open")
        t.swap_hands(player)
    end
    t.run_ticks(2)
end

return table.freeze(eva)
