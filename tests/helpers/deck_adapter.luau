-- A map stores the individual runs that the editor places as one fitting.
type Member = { conduit: "pipe" | "power", channel: string }

local members: { Member } = {
    { conduit = "pipe", channel = "l1" },
    { conduit = "pipe", channel = "l2" },
    { conduit = "pipe", channel = "l3" },
    { conduit = "pipe", channel = "l4" },
    { conduit = "pipe", channel = "l5" },
    { conduit = "power", channel = "l1" },
    { conduit = "power", channel = "l2" },
    { conduit = "power", channel = "l3" },
}

local deck = { members = table.freeze(members) }

function deck.run(conduit: string, x: number, y: number, channel: string, kind: string, facing: number): string
    return string.format(
        '(x: %d, y: %d, conduit: "%s", channel: "%s", kind: "%s", facing: %d),',
        x, y, conduit, channel, kind, facing
    )
end

-- Omit the fitting kind to provide eight ordinary runs at its mouth.
function deck.runs(x: number, y: number, kind: string?, facing: number): string
    local runs = ""
    for _, member in deck.members do
        local run = kind or (if member.conduit == "pipe" then "standard" else "cable")
        runs ..= deck.run(member.conduit, x, y, member.channel, run, facing)
    end
    return runs
end

return table.freeze(deck)
