-- Pack-side power-loss preconditions over the generic `t.destroy` and
-- `t.set_store_charge` spec verbs.
local power = {}

-- Advances past the next phase-aligned 2 s electrical pass boundary
-- plus one tick so pack handlers (`flow.store.done`) settle.
function power.pass()
    local every = 2 * t.tick_hz()
    t.run_ticks(every - t.now() % every + 1)
end

-- Removes any listed generators and drains any listed stores to zero;
-- the segments de-energize at the next electrical pass.
function power.remove(generators: { { number } }, stores: { { number } })
    for _, at in ipairs(generators) do
        local gen = assert(
            t.structure_at(at[1], at[2]),
            "expected generator at (" .. at[1] .. ", " .. at[2] .. ")"
        )
        assert(gen.id == "generator", "expected generator, got " .. gen.id)
        assert(t.destroy(gen.entity) == nil, "generator removed")
    end
    for _, at in ipairs(stores) do
        t.set_store_charge(at[1], at[2], 0.0)
    end
end

-- `power.remove`, then one electrical pass so segments de-energize cleanly.
function power.cut(generators: { { number } }, stores: { { number } })
    power.remove(generators, stores)
    power.pass()
end

return power
