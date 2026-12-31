local clock = require("@helpers/clock")
local composition = require("@helpers/composition")
local ui_controls = require("@helpers/ui_controls")

-- BLOOD IDENTITY, legs 1-4 plus crew record, donor DNA vs synthetic
-- no-donor value, same-name Mind keying, and deck decal forensics
-- (`content/lib/blood_identity.luau`, `content/lib/crew/crew_record.luau`,
-- `content/lib/bloodshed.luau`).
--
-- One ward, three crew, a syringe and three beakers: the donor is O-,
-- the receiver is A+, and the medic operates. Seed 327 deals exactly
-- that trio off tg's weights, and the precondition pins all three
-- types, so an engine that rerolls its draws fails here loudly rather
-- than halfway through a leg.
--
-- The bodies hold row 1 and the glass row 2, so the medic's whole
-- round is the (2,1)-(2,2) stair plus the empty row 2: nobody ever
-- steps onto an occupied tile.
--
--   1. Compatible O- into A+ settles silently after one meet: the
--      receiver stays A+, no toxin, one settle write.
--   2. Incompatible A+ into O- is refused with tg's toxin at half the
--      transfused volume (blood.dm:406-410): the receiver stays O-,
--      the donor blood is expelled, the toxin stays and charges.
--   3. A split draw keeps the rider on both halves: two draws off the
--      donor into two beakers, no meetings, both typed O-.
--   4. Blood drawn back out of blood+water clears `blood_identity` as
--      carrier-gone: the emptied mix is riderless, the receiving
--      beaker keeps the type, nothing met.
local SEED = 327
-- Roster indices (content/rosters/blood_types.luau, tg's weights order).
local O_MINUS, A_PLUS = 0, 3
local NO_DONOR_DNA = 0
local TYPE_NAMES = table.freeze({ "O-", "O+", "A-", "A+", "B-", "B+", "AB-", "AB+" })
local NORMAL = 14.0 -- 560 u x 0.025 mol/u = 14 mol (code/__DEFINES/mobs.dm:20).

t.world(
    [==[(
    name: "transfusion ward",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [ "######", "#....#", "#....#", "######" ],
            structures: [
                (2, 1, "player_spawn", { "jobs": "medic" }),
                (1, 1, "player_spawn", { "jobs": "assistant" }),
                (3, 1, "player_spawn", { "jobs": "engineer" }),
            ],
            items: [
                (2, 2, "syringe"),
                (1, 2, "beaker"),
                (3, 2, "beaker_large"),
                (4, 2, "beaker.water"),
            ],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
        "......",
    ],
)]==],
    SEED
)

local medic = t.join("medic")
local donor = t.join("assistant")
local receiver = t.join("engineer")
t.run_ticks(3)
assert(t.pos(medic) == 2, "the medic holds the middle tile")
assert(t.pos(donor) == 1, "the donor is on the medic's west")
assert(t.pos(receiver) == 3, "the receiver is on the medic's east")

local function said(who: number, needle: string): boolean
    return (" " .. table.concat(t.messages(who), " || ") .. " "):find(needle, 1, true) ~= nil
end
local function close(got: number, want: number, what: string)
    assert(math.abs(got - want) < 1e-9, ("%s: wanted %g, got %g"):format(what, want, got))
end
local function near(got: number, want: number, slack: number, what: string)
    assert(math.abs(got - want) < slack, ("%s: wanted %g, got %g"):format(what, want, got))
end
local function blood_of(p: number): number
    return ui_controls.number(assert(t.body(p)).fluid)
end
local function body_name(x: number, y: number): string
    local here = assert(t.bodies_at(x, y), "a body stands there")
    assert(#here == 1, "exactly one body stands there")
    return (here[1] :: any).name
end
-- The ledger's `blood_identity` rows for one event, oldest first.
local function kind_rows(event: string): { any }
    local out: { any } = {}
    for _, row in ipairs(t.ledger_rows(event)) do
        local r = row :: any
        if r.rider == "blood_identity" then
            table.insert(out, r)
        end
    end
    return out
end
-- A RiderSet row's numeric field by name.
local function set_field(row: any, field_name: string): number?
    if row.fields == nil then
        return nil
    end
    for _, field in row.fields do
        local f = field :: any
        if f.name == field_name and typeof(f.value) == "number" then
            return f.value
        end
    end
    return nil
end
local function set_type(row: any): number?
    return set_field(row, "type")
end
local function set_dna(row: any): number?
    return set_field(row, "dna")
end
-- A vessel or body's settled numeric rider field; nil when it holds none.
local function rider_field(target: SpecObservedTarget, field_name: string): number?
    local entries = t.riders(target)
    if entries == nil then
        return nil
    end
    for _, entry in entries do
        if entry.id == "blood_identity" then
            local v: any = entry.fields[field_name]
            if typeof(v) == "number" then
                return v
            end
        end
    end
    return nil
end
local function rider_type(target: SpecObservedTarget): number?
    return rider_field(target, "type")
end
local function rider_dna(target: SpecObservedTarget): number?
    return rider_field(target, "dna")
end
type CrewRecordRow = {
    name: string,
    role: string,
    blood_type: string?,
}
local function read_crew_record(viewer: number): { CrewRecordRow }
    local panel = ui_controls.record(assert(t.ui(viewer, "crew_record"), "crew record window opens"))
    assert(panel.document == "script", "crew record is a script document")
    local data = ui_controls.record(panel.data)
    assert(
        ui_controls.label_reference(data.title, "pack") == "lunatic/tfs:ui.crew_record.title",
        "crew record carries its localized title"
    )
    local rows: { CrewRecordRow } = {}
    for index = 1, 32 do
        local raw = data[string.format("row_%03d", index)]
        if raw == nil then
            break
        end
        local ref = ui_controls.label_reference(raw, "pack")
        assert(
            ref == "lunatic/tfs:ui.crew_record.entry"
                or ref == "lunatic/tfs:ui.crew_record.entry_untyped",
            "crew record row uses the keyed entry label"
        )
        rows[#rows + 1] = {
            name = assert(ui_controls.label_argument(raw, "name", "plain"), "row names the crewman"),
            role = assert(
                ui_controls.label_argument(raw, "role", "ref", "pack"),
                "row carries a keyed role label"
            ),
            blood_type = ui_controls.label_argument(raw, "blood_type", "plain"),
        }
    end
    return rows
end
local function tree_has_text(node: unknown, want: string): boolean
    if type(node) ~= "table" then
        return false
    end
    local rec = ui_controls.record(node)
    if rec.text == want or rec.label == want or rec.title == want or rec.value == want then
        return true
    end
    for _, child in rec do
        if type(child) == "table" and tree_has_text(child, want) then
            return true
        end
    end
    return false
end
local function step(dir: "east" | "west" | "south" | "north")
    t.move(medic, dir)
    t.run_ticks(3)
end
local function at(x: number, y: number): boolean
    local mx, my = t.pos(medic)
    return mx == x and my == y
end
local function go(x: number, y: number)
    local mx, my = t.pos(medic)
    while mx < x do
        step("east")
        mx += 1
    end
    while mx > x do
        step("west")
        mx -= 1
    end
    while my < y do
        step("south")
        my += 1
    end
    while my > y do
        step("north")
        my -= 1
    end
    assert(at(x, y), ("the medic reaches %d,%d"):format(x, y))
end
local function take(id: string, x: number, y: number)
    go(x, y)
    if t.hands(medic).held ~= nil then
        t.drop(medic)
        t.tick()
    end
    local target = assert(t.target_at(medic, x, y, id), "the " .. id .. " is there")
    t.click(medic, x, y, target)
    t.run_ticks(2)
end
local function pour_into(id: string, x: number, y: number)
    go(x, y)
    local target = assert(t.target_at(medic, x, y, id), "the " .. id .. " is there")
    t.click(medic, x, y, target)
    t.run_ticks(2)
end
-- The syringe dial, tracked the way delivery_test does: it ships on
-- DRAW, each press turns it round, and the sentence says which way.
local dial = "draw"
local function flip()
    t.use_self(medic)
    t.run_ticks(2)
    if dial == "draw" then
        assert(said(medic, "set the syringe to inject"), "turned round to inject")
        dial = "inject"
    else
        assert(said(medic, "set the syringe to draw"), "turned back to draw")
        dial = "draw"
    end
end
-- A needle on someone else is three seconds of standing still, from
-- the tile beside them (delivery_test.luau).
local function draw_from(patient: number)
    assert(dial == "draw", "the barrel is pointed out of the body")
    go(2, 1)
    local x = t.pos(patient)
    t.click(medic, x, 1, t.body_target(medic, patient))
    t.run_ticks(clock.deadline_ticks(3) + 2)
end
local function inject_into(patient: number)
    assert(dial == "inject", "the barrel is pointed into the body")
    go(2, 1)
    local x = t.pos(patient)
    t.click(medic, x, 1, t.body_target(medic, patient))
    t.run_ticks(clock.deadline_ticks(3) + 2)
end
-- The syringe's observed target, captured before the first take and
-- held onto: a syringe in hand is on no tile, but its target keeps
-- reading (delivery_test.luau).
local syringe_target: SpecObservedTarget? = nil
local function held_blood(): number
    local in_barrel = assert(t.contents(assert(syringe_target, "the syringe is targeted")), "the barrel reads")
    return in_barrel.blood or 0
end

-- ---------------------------------------------------------------
-- THE DEAL. Three stamps, one per body, off tg's weights -- and this
-- seed's trio is the pair the legs need plus their operator.
-- ---------------------------------------------------------------
t.run_seconds(3)
local donor_owner, receiver_owner, medic_owner =
    body_name(1, 1), body_name(3, 1), body_name(2, 1)
local stamps = kind_rows("rider_set")
assert(#stamps == 3, ("three bodies are stamped, got %d"):format(#stamps))
local dealt: { [string]: number } = {}
local dealt_dna: { [string]: number } = {}
for _, row in stamps do
    dealt[row.owner] = assert(set_type(row), "a stamp names its type")
    dealt_dna[row.owner] = assert(set_dna(row), "a stamp names its donor dna")
end
assert(dealt[donor_owner] == O_MINUS, "the donor drew O-")
assert(dealt[receiver_owner] == A_PLUS, "the receiver drew A+")
assert(dealt[medic_owner] == A_PLUS, "the medic drew A+")
local donor_dna = dealt_dna[donor_owner]
local receiver_dna = dealt_dna[receiver_owner]
local medic_dna = dealt_dna[medic_owner]
assert(
    donor_dna > 0 and receiver_dna > 0 and medic_dna > 0,
    "every crewman receives a positive donor dna token"
)
assert(
    donor_dna ~= NO_DONOR_DNA and receiver_dna ~= NO_DONOR_DNA and medic_dna ~= NO_DONOR_DNA,
    "crew donor dna is distinct from the synthetic no-donor value"
)
assert(
    donor_dna ~= receiver_dna and donor_dna ~= medic_dna and receiver_dna ~= medic_dna,
    "each crewman receives a distinct donor dna token"
)
for _, who in { medic, donor, receiver } do
    near(blood_of(who), NORMAL, 1e-9, "everyone starts at the plan normal")
end
assert(#t.script_errors() == 0, "stamping runs clean")

-- ---------------------------------------------------------------
-- CREW RECORD. Any crew ID card displays each player's blood type.
-- ---------------------------------------------------------------
t.unequip(medic, "id")
t.run_ticks(2)
assert(t.hands(medic).held == "id_medical", "the medic unclips their medical ID")
t.use_self(medic)
t.run_ticks(2)
local crew_rows = read_crew_record(medic)
assert(#crew_rows == 3, ("crew record lists all three crew, got %d"):format(#crew_rows))
local record_by_name: { [string]: CrewRecordRow } = {}
for _, row in crew_rows do
    record_by_name[row.name] = row
end
assert(
    record_by_name[donor_owner] ~= nil
        and record_by_name[donor_owner].role == "lunatic/tfs:ui.crew.role.assistant"
        and record_by_name[donor_owner].blood_type == "O-",
    "crew record shows the donor's O- blood type"
)
assert(
    record_by_name[receiver_owner] ~= nil
        and record_by_name[receiver_owner].role == "lunatic/tfs:ui.crew.role.engineer"
        and record_by_name[receiver_owner].blood_type == "A+",
    "crew record shows the receiver's A+ blood type"
)
assert(
    record_by_name[medic_owner] ~= nil
        and record_by_name[medic_owner].role == "lunatic/tfs:ui.crew.role.medic"
        and record_by_name[medic_owner].blood_type == "A+",
    "crew record shows the medic's A+ blood type"
)
local record_tree = t.ui_tree(medic)
assert(
    tree_has_text(record_tree, donor_owner .. " (Assistant) — Blood type: O-"),
    "rendered crew record displays the donor's blood type"
)
assert(
    tree_has_text(record_tree, receiver_owner .. " (Station Engineer) — Blood type: A+"),
    "rendered crew record displays the receiver's blood type"
)
assert(
    tree_has_text(record_tree, medic_owner .. " (Medical Doctor) — Blood type: A+"),
    "rendered crew record displays the medic's blood type"
)
t.ui_close(medic, "crew_record")
t.equip(medic)
t.run_ticks(2)
assert(t.hands(medic).held == nil and t.worn(medic).id == "id_medical", "medic re-equips ID card")
assert(#t.script_errors() == 0, "the crew record leg runs clean")

syringe_target = assert(t.target_at(medic, 2, 2, "syringe"), "the syringe is on the bench")
take("syringe", 2, 2)

-- ---------------------------------------------------------------
-- LEG 1. Compatible O- into A+ settles silently after one meet.
-- ---------------------------------------------------------------
local arrived0, set0, cleared0 =
    #kind_rows("rider_arrived"), #kind_rows("rider_set"), #kind_rows("rider_cleared")
draw_from(donor)
local barrel = held_blood()
assert(barrel > 0.01, ("the draw fills the barrel, with %g"):format(barrel))
assert(
    rider_dna(assert(syringe_target)) == donor_dna,
    "the syringe carries the donor's dna"
)
flip()
inject_into(receiver)
local moved = barrel - held_blood()
assert(moved > 0.01, ("the transfusion moved blood, %g"):format(moved))
close(t.circulation(receiver).toxin or 0, 0, "compatible blood settles silently: no toxin")
assert(#kind_rows("rider_arrived") - arrived0 == 2, "the draw arrived, then the meet")
assert(#kind_rows("rider_set") - set0 == 1, "the dispatcher settled once")
assert(#kind_rows("rider_cleared") - cleared0 == 1, "the emptied barrel clears")
local function new_meets(owner: string, from: number): number
    local meets = 0
    local rows = kind_rows("rider_arrived")
    for i = from + 1, #rows do
        if rows[i].owner == owner then
            meets += 1
        end
    end
    return meets
end
assert(new_meets(receiver_owner, arrived0) == 1, "exactly one meet, on the receiver")
local settle = kind_rows("rider_set")[set0 + 1]
assert(settle.owner == receiver_owner, "the settle is the receiver's")
assert(set_type(settle) == A_PLUS, "and the receiver stays A+")
assert(set_dna(settle) == receiver_dna, "and the receiver keeps its own donor dna")
assert(#t.script_errors() == 0, "the compatible leg runs clean")

-- ---------------------------------------------------------------
-- LEG 2. Incompatible A+ into O- is refused with tg's toxin at half
-- the transfused volume (blood.dm:406-410).
-- ---------------------------------------------------------------
arrived0, set0, cleared0 = #kind_rows("rider_arrived"), #kind_rows("rider_set"), #kind_rows("rider_cleared")
flip()
draw_from(receiver)
barrel = held_blood()
assert(barrel > 0.01, ("the draw fills the barrel, with %g"):format(barrel))
assert(
    rider_dna(assert(syringe_target)) == receiver_dna,
    "the syringe carries the receiver's dna on the reverse draw"
)
flip()
inject_into(donor)
moved = barrel - held_blood()
assert(moved > 0.01, ("the transfusion moved blood, %g"):format(moved))
-- Half the volume, to within one metabolism pass: the toxin burns
-- 0.005 a pass from the moment it lands.
near(t.circulation(donor).toxin or 0, moved / 2, 0.006, "tg's toxin at half the transfused volume")
assert((t.circulation(donor).toxin or 0) > 0, "and the reaction is real")
assert(#kind_rows("rider_arrived") - arrived0 == 2, "the draw arrived, then the meet")
assert(#kind_rows("rider_set") - set0 == 1, "the dispatcher settled once")
assert(new_meets(donor_owner, arrived0) == 1, "exactly one meet, on the donor")
settle = kind_rows("rider_set")[set0 + 1]
assert(settle.owner == donor_owner, "the settle is the donor's")
assert(set_type(settle) == O_MINUS, "and the donor stays O-: refused")
assert(set_dna(settle) == donor_dna, "and the donor keeps its own donor dna")
-- Refused means expelled: the harmony pass trims donor blood only, so
-- the blood is back on the line while the toxin is still charging.
t.run_seconds(4)
near(blood_of(donor), NORMAL, 1e-9, "the donor blood is expelled to the normal")
assert((t.circulation(donor).toxin or 0) > 0, "the toxin stays beside it")
assert(ui_controls.number(t.health(donor).tox) > 0, "and it charges for its stay")
assert(#t.script_errors() == 0, "the incompatible leg runs clean")

-- ---------------------------------------------------------------
-- LEG 3. A split draw keeps the rider on both halves.
-- ---------------------------------------------------------------
set0 = #kind_rows("rider_set")
flip()
draw_from(donor)
flip()
pour_into("beaker", 1, 2)
flip()
draw_from(donor)
flip()
pour_into("beaker_large", 3, 2)
local half_a = assert(t.target_at(medic, 1, 2, "beaker"), "half A is on the bench")
local half_b = assert(t.target_at(medic, 3, 2, "beaker_large"), "half B is on the bench")
assert(rider_type(half_a) == O_MINUS, "half A keeps the donor's type")
assert(rider_type(half_b) == O_MINUS, "half B keeps the donor's type")
assert(rider_dna(half_a) == donor_dna, "half A keeps the donor's dna")
assert(rider_dna(half_b) == donor_dna, "half B keeps the donor's dna")
assert(#kind_rows("rider_set") - set0 == 0, "the same rider returning is never a meeting")
assert(#t.script_errors() == 0, "the split leg runs clean")

-- ---------------------------------------------------------------
-- LEG 4. Blood drawn back out of blood+water clears the kind as
-- carrier-gone.
-- ---------------------------------------------------------------
arrived0, set0, cleared0 = #kind_rows("rider_arrived"), #kind_rows("rider_set"), #kind_rows("rider_cleared")
-- Half B becomes the mix: two 10 u water pours beside its blood.
take("beaker.water", 4, 2)
pour_into("beaker_large", 3, 2)
pour_into("beaker_large", 3, 2)
-- And half B is poured back out into half A, the same rider all along.
local mix = assert(t.target_at(medic, 3, 2, "beaker_large"), "the mix beaker is on the bench")
take("beaker_large", 3, 2)
pour_into("beaker", 1, 2)
pour_into("beaker", 1, 2)
pour_into("beaker", 1, 2)
assert(next(assert(t.contents(mix))) == nil, "the mix beaker is empty")
assert(#(t.riders(mix) or {}) == 0, "and riderless")
local kept_half_a = assert(t.target_at(medic, 1, 2, "beaker"), "half A is on the bench")
assert(rider_type(kept_half_a) == O_MINUS, "the receiving beaker keeps the type")
assert(rider_dna(kept_half_a) == donor_dna, "the receiving beaker keeps the donor dna")
assert(#kind_rows("rider_arrived") - arrived0 == 0, "no arrival is a meeting here")
assert(#kind_rows("rider_set") - set0 == 0, "so the dispatcher never writes")
local cleared = kind_rows("rider_cleared")
assert(#cleared - cleared0 == 1, "one clearing, the emptied mix")
-- The envelope's own `cause` shadows the row's (a row link, not the
-- word), so the word is read off the Debug flatten: one row carries
-- this kind, this owner and `carrier_gone` together, and no earlier
-- clearing shares the owner.
local gone = cleared[cleared0 + 1]
for i = 1, cleared0 do
    assert(cleared[i].owner ~= gone.owner, "no earlier clearing shares the mix beaker")
end
assert(
    t.ledger_has("RiderCleared", "blood_identity", gone.owner, "carrier_gone"),
    "as carrier-gone"
)
assert(#t.script_errors() == 0, "the carrier-gone leg runs clean")

-- ---------------------------------------------------------------
-- LEG 5. Vessel donor `dna` vs synthetic `NO_DONOR_DNA`, same-name
-- crew Mind keying, and deck decal forensics keyed by decal instance.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "forensics ward",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [ "######", "#....#", "#....#", "#....#", "######" ],
            structures: [
                (2, 1, "player_spawn", { "jobs": "medic" }),
                (3, 1, "player_spawn", { "jobs": "assistant" }),
            ],
            items: [
                (1, 1, "toolbox"),
                (1, 2, "decal_painter"),
                (1, 2, "blood_pack.o_minus"),
                (2, 2, "syringe"),
                (2, 2, "beaker"),
                (2, 2, "blood_pack.a_plus"),
                (3, 2, "blood_pack.random"),
            ],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
        "......",
        "......",
    ],
)]==],
    41
)

local SHARED_NAME = "Alex Vance"
local medic2 = t.connect()
local victim2 = t.connect()

local function prepare_and_ready(session: number, name: string, job: string): ()
    local accepted = assert(
        t.prepare(session, {
            name = name,
            choices = { ranked = { job }, fallback = false },
        }),
        "connected player accepts draft"
    )
    assert(accepted.draft.name == name and accepted.issue == nil, "draft accepted cleanly")
    local ready = assert(t.ready(session), "draft marked ready")
    assert(ready.ready and ready.issue == nil, "player ready cleanly")
end

prepare_and_ready(medic2, SHARED_NAME, "medic")
prepare_and_ready(victim2, SHARED_NAME, "assistant")

local prep = t.round_status()
assert(prep.phase == "preparing" and prep.connected == 2 and prep.ready == 2, "cohort ready")
local remaining_seconds = assert(prep.remaining_seconds, "countdown available")
t.preparation_steps(remaining_seconds * t.tick_hz())
assert(t.round_status().phase == "playing", "cohort starts playing")
t.run_ticks(3)
t.run_seconds(3)

-- Same-name crew still draw distinct Mind-keyed identities and both
-- appear on the crew record with their respective roles and blood types.
local medic2_type = assert(rider_type(t.body_target(medic2, medic2)), "medic2 is blood-typed")
local medic2_dna = assert(rider_dna(t.body_target(medic2, medic2)), "medic2 has donor dna")
local victim2_type = assert(rider_type(t.body_target(medic2, victim2)), "victim2 is blood-typed")
local victim2_dna = assert(rider_dna(t.body_target(medic2, victim2)), "victim2 has donor dna")
assert(
    medic2_dna > 0 and victim2_dna > 0 and medic2_dna ~= NO_DONOR_DNA and victim2_dna ~= NO_DONOR_DNA,
    "both same-named crew have positive donor dna"
)
assert(medic2_dna ~= victim2_dna, "same-named crew keep distinct donor dna tokens")

t.unequip(medic2, "id")
t.run_ticks(2)
t.use_self(medic2)
t.run_ticks(2)
local same_name_rows = read_crew_record(medic2)
assert(#same_name_rows == 2, ("both same-named crew appear, got %d"):format(#same_name_rows))
local saw_medic2, saw_victim2 = false, false
for _, row in same_name_rows do
    assert(row.name == SHARED_NAME, "crew record keeps the shared name")
    if row.role == "lunatic/tfs:ui.crew.role.medic" then
        assert(row.blood_type == TYPE_NAMES[medic2_type + 1], "medic2 blood type matches")
        saw_medic2 = true
    elseif row.role == "lunatic/tfs:ui.crew.role.assistant" then
        assert(row.blood_type == TYPE_NAMES[victim2_type + 1], "victim2 blood type matches")
        saw_victim2 = true
    end
end
assert(saw_medic2 and saw_victim2, "crew record separates both same-named crewmen")
t.ui_close(medic2, "crew_record")
t.equip(medic2)
t.run_ticks(2)

-- Vessel donor `dna` vs synthetic blood pack `NO_DONOR_DNA = 0`.
local pack_o = assert(t.target_at(medic2, 1, 2, "blood_pack.o_minus"), "O- blood pack on bench")
local pack_a = assert(t.target_at(medic2, 2, 2, "blood_pack.a_plus"), "A+ blood pack on bench")
local pack_r = assert(t.target_at(medic2, 3, 2, "blood_pack.random"), "random blood pack on bench")
assert(rider_type(pack_o) == O_MINUS, "O- synthetic pack keeps O- type")
assert(rider_dna(pack_o) == NO_DONOR_DNA, "O- synthetic pack uses NO_DONOR_DNA")
assert(rider_type(pack_a) == A_PLUS, "A+ synthetic pack keeps A+ type")
assert(rider_dna(pack_a) == NO_DONOR_DNA, "A+ synthetic pack uses NO_DONOR_DNA")
assert(rider_type(pack_r) ~= nil, "random synthetic pack carries a blood type")
assert(rider_dna(pack_r) == NO_DONOR_DNA, "random synthetic pack uses NO_DONOR_DNA")

local syr2 = assert(t.target_at(medic2, 2, 2, "syringe"), "syringe on bench")
t.click(medic2, 2, 2, syr2)
t.run_ticks(2)
assert(t.hands(medic2).held == "syringe", "medic2 picks up syringe")
t.click(medic2, 3, 1, t.body_target(medic2, victim2))
t.run_ticks(clock.deadline_ticks(3) + 2)
assert(rider_type(syr2) == victim2_type, "syringe carries donor blood type")
assert(rider_dna(syr2) == victim2_dna, "syringe carries donor dna")
assert(rider_dna(syr2) ~= NO_DONOR_DNA, "donor syringe dna differs from synthetic NO_DONOR_DNA")

t.use_self(medic2)
t.run_ticks(2)
local bkr2 = assert(t.target_at(medic2, 2, 2, "beaker"), "beaker on bench")
t.click(medic2, 2, 2, bkr2)
t.run_ticks(2)
assert(rider_type(bkr2) == victim2_type, "beaker carries donor blood type")
assert(rider_dna(bkr2) == victim2_dna, "beaker carries donor dna")
assert(rider_dna(bkr2) ~= rider_dna(pack_o), "donor vessel dna differs from synthetic pack")
t.drop(medic2)
t.run_ticks(2)

-- Deck decal forensics: stored per blood decal instance by `bloodshed.luau`,
-- distinct from vessel `blood_identity` riders, and updated on fresh decals.
local function blood_decal_at(x: number, y: number): SpecDecal?
    for _, decal in t.decals_at(x, y) do
        if decal.decal == "spill" then
            return decal
        end
    end
    return nil
end

local function ledger_int(raw: unknown): number?
    if type(raw) == "number" then
        return raw
    end
    if type(raw) == "string" then
        return tonumber(raw)
    end
    return nil
end

local function forensics_row_for(instance: number): ui_controls.Record?
    local match: ui_controls.Record? = nil
    for _, row in t.ledger_rows("lunatic/tfs:deck_blood_forensics") do
        local fields = ui_controls.record(row.fields)
        if ledger_int(fields.instance) == instance then
            match = fields
        end
    end
    return match
end

local rider_sets_before_wound = #kind_rows("rider_set")
local toolbox = assert(t.target_at(medic2, 1, 1, "toolbox"), "toolbox on deck")
t.click(medic2, 1, 1, toolbox)
t.run_ticks(2)
assert(t.hands(medic2).held == "toolbox", "medic2 holds toolbox")
t.click(medic2, 3, 1, t.body_target(medic2, victim2))
t.run_ticks(10)

local mark1 = assert(blood_decal_at(3, 1), "wound places a blood decal on victim's tile")
assert(mark1.paint == "blood", "blood decal wears wound paint")
local row1 = assert(
    forensics_row_for(mark1.instance),
    "deck forensics is keyed by the blood decal instance"
)
assert(row1.victim == SHARED_NAME, "deck forensics names the wounded victim")
assert(ledger_int(row1.dna) == victim2_dna, "deck forensics records the victim's donor dna")
assert(row1.blood_type == TYPE_NAMES[victim2_type + 1], "deck forensics records victim's blood type")
assert(
    #kind_rows("rider_set") == rider_sets_before_wound,
    "deck forensics does not write vessel blood_identity riders"
)

-- Erase the blood decal and wound again: the replacement decal mints a
-- fresh instance id with its own forensics entry.
t.move(victim2, "east")
t.run_ticks(clock.deadline_ticks(0.3) + 2)
assert(t.pos(victim2) == 4, "victim2 steps clear of the blood decal")

t.drop(medic2)
t.run_ticks(2)
local painter = assert(t.target_at(medic2, 1, 2, "decal_painter"), "decal painter on deck")
t.click(medic2, 1, 2, painter)
t.run_ticks(2)
assert(t.hands(medic2).held == "decal_painter", "medic2 holds decal painter")
t.use_self(medic2)
t.tick()
ui_controls.press(medic2, "/dial/mode/1")
t.run_ticks(2)
composition.click_deck(medic2, 3, 1)
t.run_ticks(2)
assert(blood_decal_at(3, 1) == nil, "decal painter erase mode removes the first blood decal")

t.move(victim2, "west")
t.run_ticks(clock.deadline_ticks(0.3) + 2)
assert(t.pos(victim2) == 3, "victim2 returns to the cleaned tile")

t.drop(medic2)
t.run_ticks(2)
local toolbox_again = assert(t.target_at(medic2, 2, 1, "toolbox"), "toolbox at medic2's feet")
t.click(medic2, 2, 1, toolbox_again)
t.run_ticks(2)
assert(t.hands(medic2).held == "toolbox", "medic2 picks up toolbox again")
t.click(medic2, 3, 1, t.body_target(medic2, victim2))
t.run_ticks(10)

local mark2 = assert(blood_decal_at(3, 1), "second wound places a fresh blood decal")
assert(mark2.instance > mark1.instance, "fresh blood decal receives a new instance id")
local row2 = assert(
    forensics_row_for(mark2.instance),
    "fresh deck forensics entry is keyed to the new decal instance"
)
assert(row2.victim == SHARED_NAME, "fresh deck forensics names the victim")
assert(ledger_int(row2.dna) == victim2_dna, "fresh deck forensics records the victim's donor dna")
assert(
    row2.blood_type == TYPE_NAMES[victim2_type + 1],
    "fresh deck forensics records the victim's blood type"
)
assert(#t.script_errors() == 0, "donor dna, synthetic packs, crew record, and deck forensics run clean")
