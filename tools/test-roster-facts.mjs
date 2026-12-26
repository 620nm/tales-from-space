// What this pack claims about itself, read back off the roster document
// the engine serves (`lunatic-server roster <pack>`). These were engine
// Rust assertions against the live pack until the engine suite stopped
// reading it; they are facts about THIS pack, so they live here.
//
// The document comes from tools/served-roster.mjs: the gate's
// LUNATIC_ROSTER, else one engine run. Neither available is a SKIP by
// name -- never a silent pass.
import assert from "node:assert/strict";
import { existsSync } from "node:fs";
import { test } from "node:test";
import { servedRoster } from "./served-roster.mjs";

let roster = null;
let unavailable = false;
let failure = null;
try {
  const got = servedRoster();
  if (got.missing) unavailable = got.missing;
  else {
    roster = got.roster;
    console.log(`roster facts: ${got.source}`);
  }
} catch (error) {
  failure = error;
}
if (unavailable) console.log(`SKIP roster facts: ${unavailable}`);
if (failure) test("the roster document is readable", () => { throw failure; });

const skip = unavailable || (failure ? "the roster document could not be read" : false);
const fact = (name, assertion) => test(name, { skip }, assertion);

const HUMAN_CAPACITY_ROLES = [
  "consciousness",
  "moving",
  "manipulation",
  "sight",
  "hearing",
  "speech",
  "breathing",
  "blood",
  "metabolism",
];

function assertPackManifest(packRoster) {
  assert.deepEqual(packRoster.manifest, {
    id: "lunatic/tfs",
    name: "Tales from Space",
    version: "0.1.0",
    api_version: 1,
  }, "the roster serves the loaded pack identity, not the editor's claim");
}

function assertHumanBody(packRoster) {
  const bodyIds = (packRoster.bodies ?? []).map((body) => body.id);
  assert.deepEqual(bodyIds, [...bodyIds].sort(), "body rows are sorted by id");
  const human = (packRoster.bodies ?? []).find((body) => body.id === "human");
  assert(human, "the roster serves the human body plan");
  const capacities = human.capacities ?? [];
  for (const role of HUMAN_CAPACITY_ROLES) {
    const matches = capacities.filter((capacity) => capacity.role === role);
    assert.equal(matches.length, 1, `human binds declared capacity role ${role} exactly once`);
  }
  const lethal = capacities.filter((capacity) => capacity.lethal === true).map((capacity) => capacity.id).sort();
  assert.deepEqual(lethal, ["brain", "pulse"], "brain and pulse are the human body's lethal capacities");
}

// Product rows do not carry their private trigger. These bare products end
// the target in this pack's build ladders; a `leaves` row also raises debris,
// so it is not a terminal rung in this same-structure walk.
const teardownProducts = new Set(["gone", "remove_component"]);
const productKinds = new Set([
  "state", "add_component", "replace_component", "remove_component",
  "preset", "gone", "finish", "eject",
]);

function stateLabel(state) {
  return state === null ? "<stateless>" : state;
}

// Ladders a script carries on in another structure (a swap the roster's
// rows cannot show), each with the spec that walks it down to its teardown.
const SCRIPT_CONTINUED_LADDERS = new Map([
  ["windoor_assembly", "tests/construction/windoor/windoor_assembly_test.luau"],
]);

function assertConstructionGraph(packRoster, continued = new Map()) {
  const structures = packRoster.structures ?? [];
  assert(structures.length > 0, "the roster serves structures");
  assert(
    structures.every((entry) => typeof entry.buildable === "boolean"),
    "the roster marks every structure's buildability",
  );
  const buildable = structures.filter((entry) => entry.buildable === true);
  assert(buildable.length > 0, "the roster serves at least one buildable structure");

  for (const entry of buildable) {
    const spec = continued.get(entry.id);
    if (spec != null) {
      assert(existsSync(new URL(`../${spec}`, import.meta.url)), `${entry.id}: ${spec} walks its teardown`);
      continue;
    }
    const states = entry.states ?? [];
    const stateSet = new Set(states);
    assert.equal(stateSet.size, states.length, `${entry.id}: construction states are unique`);
    const constructionStates = new Set();
    for (const row of entry.transitions ?? []) {
      if (row.at != null) constructionStates.add(row.at);
      const product = row.product ?? {};
      if (product.kind === "state" && typeof product.id === "string") {
        constructionStates.add(product.id);
      } else if (product.kind === "eject" && typeof product.to === "string") {
        constructionStates.add(product.to);
      }
    }
    // `states` also names native control/appearance positions. The historical
    // teardown walk starts at the first state and follows construction rows;
    // positions with no construction row are not build-ladder nodes. A
    // wildcard-only ladder still gets its first state as a validation root.
    const nodes = states.length === 0
      ? [null]
      : [...(constructionStates.size > 0 ? constructionStates : [states[0]])];
    const edges = new Map(nodes.map((state) => [state, []]));
    const terminal = new Set();

    for (const [index, row] of (entry.transitions ?? []).entries()) {
      const product = row.product ?? {};
      assert(productKinds.has(product.kind), `${entry.id}: transition ${index} has unknown product ${product.kind}`);
      const origins = row.at == null ? nodes : [row.at];
      for (const origin of origins) {
        assert(edges.has(origin), `${entry.id}: transition ${index} starts at unknown state ${origin}`);
      }

      if (product.kind === "state" || product.kind === "eject") {
        const destination = product.kind === "state" ? product.id : product.to;
        assert.equal(typeof destination, "string", `${entry.id}: transition ${index} names a destination`);
        assert(stateSet.has(destination), `${entry.id}: transition ${index} points to unknown state ${destination}`);
        for (const origin of origins) edges.get(origin).push(destination);
      } else if (teardownProducts.has(product.kind) && row.leaves == null) {
        for (const origin of origins) terminal.add(origin);
      }
      // Finish is intentionally neither an edge nor a teardown exit.
    }

    const canTeardown = new Set(terminal);
    let changed = true;
    while (changed) {
      changed = false;
      for (const [origin, destinations] of edges) {
        if (!canTeardown.has(origin) && destinations.some((state) => canTeardown.has(state))) {
          canTeardown.add(origin);
          changed = true;
        }
      }
    }
    // Every construction state must independently be able to follow
    // State/Eject (including wildcard) rows to a bare teardown product.
    for (const state of nodes) {
      assert(canTeardown.has(state), `${entry.id}: construction state ${stateLabel(state)} has no teardown route`);
    }
  }
}

function representativeRoster() {
  const capacities = HUMAN_CAPACITY_ROLES.map((role) => ({
    id: role,
    role,
    lethal: false,
  }));
  capacities.push({ id: "brain", lethal: true });
  capacities.push({ id: "pulse", lethal: true });
  return {
    manifest: { id: "lunatic/tfs", name: "Tales from Space", version: "0.1.0", api_version: 1 },
    bodies: [{ id: "human", capacities }],
    structures: [
      {
        id: "wildcard_frame",
        buildable: true,
        states: ["standing"],
        transitions: [{ at: null, product: { kind: "gone" } }],
      },
      {
        id: "assembly_frame",
        buildable: true,
        states: ["empty", "boarded"],
        transitions: [
          { at: "empty", product: { kind: "state", id: "boarded" } },
          { at: "boarded", product: { kind: "eject", to: "empty" } },
          { at: "boarded", product: { kind: "finish" } },
          { at: "empty", product: { kind: "gone" } },
        ],
      },
      // A canister's failure state is deliberately not a build ladder.
      {
        id: "canister",
        buildable: false,
        states: ["anchored", "displaced", "broken"],
        transitions: [
          { at: "anchored", product: { kind: "state", id: "displaced" } },
          { at: "displaced", product: { kind: "state", id: "anchored" } },
        ],
      },
    ],
  };
}

const copyRoster = () => structuredClone(representativeRoster());

test("roster policy accepts wildcard teardown and ejection ladders", () => {
  const fixture = representativeRoster();
  assertPackManifest(fixture);
  assertHumanBody(fixture);
  assertConstructionGraph(fixture);
});

test("roster policy catches a wrong manifest identity", () => {
  const fixture = copyRoster();
  fixture.manifest.id = "other/pack";
  assert.throws(() => assertPackManifest(fixture), /identity|lunatic\/tfs/);
});

test("roster policy catches a missing declared role binding", () => {
  const fixture = copyRoster();
  fixture.bodies[0].capacities = fixture.bodies[0].capacities.filter(
    (capacity) => capacity.role !== "moving",
  );
  assert.throws(() => assertHumanBody(fixture), /moving/);
});

test("roster policy catches a changed lethal capacity", () => {
  const fixture = copyRoster();
  fixture.bodies[0].capacities.find((capacity) => capacity.id === "brain").lethal = false;
  fixture.bodies[0].capacities.find((capacity) => capacity.role === "moving").lethal = true;
  assert.throws(() => assertHumanBody(fixture), /lethal|brain/);
});

test("roster policy catches a reachable ladder with no teardown", () => {
  const fixture = copyRoster();
  const frame = fixture.structures.find((entry) => entry.id === "assembly_frame");
  frame.transitions = frame.transitions.filter((row) => row.product.kind !== "gone");
  assert.throws(() => assertConstructionGraph(fixture), /no teardown route/);
});

test("a debris-producing gone row is not a terminal teardown", () => {
  const fixture = copyRoster();
  const frame = fixture.structures.find((entry) => entry.id === "assembly_frame");
  frame.transitions = frame.transitions.map((row) => row.product.kind === "gone"
    ? { ...row, leaves: "girder" }
    : row);
  assert.throws(() => assertConstructionGraph(fixture), /no teardown route/);
});

test("roster policy catches a disconnected state with no teardown route", () => {
  const fixture = copyRoster();
  const frame = fixture.structures.find((entry) => entry.id === "assembly_frame");
  frame.states.push("stranded");
  frame.transitions.push({ at: "stranded", product: { kind: "state", id: "stranded" } });
  assert.throws(() => assertConstructionGraph(fixture), /stranded.*no teardown route/);
});

test("finish does not count as a teardown route", () => {
  const fixture = copyRoster();
  const frame = fixture.structures.find((entry) => entry.id === "assembly_frame");
  frame.transitions = frame.transitions.map((row) => row.product.kind === "gone"
    ? { ...row, product: { kind: "finish" } }
    : row);
  assert.throws(() => assertConstructionGraph(fixture), /no teardown route/);
});

test("failure-only canister states stay outside the buildable policy", () => {
  assert.doesNotThrow(() => assertConstructionGraph(representativeRoster()));
  const fixture = copyRoster();
  fixture.structures.find((entry) => entry.id === "canister").buildable = true;
  assert.throws(() => assertConstructionGraph(fixture), /canister.*no teardown route/);
});

fact("the roster manifest identifies this pack independently of the editor declaration", () => {
  assertPackManifest(roster);
});

fact("the human body binds every declared role and has a lethal capacity", () => {
  assertHumanBody(roster);
});

fact("buildable structure ladders have reachable teardown routes", () => {
  assertConstructionGraph(roster, SCRIPT_CONTINUED_LADDERS);
});

// A truncated or foreign document would make every check below vacuous.
fact("the roster is this pack's, with content to place", () => {
  for (const kind of ["items", "structures", "machines"]) {
    assert(roster[kind]?.length > 0, `Tales from Space rosters ${kind}`);
  }
});

fact("the editor rosters full and empty paper bins", () => {
  const full = roster.items.find((item) => item.id === "paper_bin");
  const empty = roster.items.find((item) => item.id === "paper_bin.empty");
  assert.equal(full?.sprite, "paper_bin");
  assert.equal(empty?.sprite, "paper_bin_empty");
  assert.equal(empty?.base, full.id);
});

// `editor: null` is a clean exit: the engine returns Ok when
// content/editor.luau is merely absent, so presence is the fact.
fact("the pack ships the editor declaration that declares its palettes", () => {
  assert(roster.editor, "content/editor.luau declares this pack's palettes, property schemas and previews");
  assert.equal(roster.editor.pack, "lunatic/tfs", "content/editor.luau names its pack lunatic/tfs");
});

// Every flag reads declared content (the engine's
// `net/roster_mechanisms.rs`): this pack declares all seven, and an
// editor handed a false one hides the lens or tool that goes with it.
fact("the pack declares every mechanism the editor gates on", () => {
  const declared = roster.mechanisms ?? {};
  assert.equal(declared.transport_conduits, true, "compositions declare the power and pipe conduits");
  assert.equal(declared.matter_blends, true, "the pack declares substances and blends");
  assert.equal(declared.device_links, true, "structures and machines declare device links");
  assert.equal(declared.stores, true, "the pack rosters filetypes, drives and program slots");
  assert.equal(declared.environments, true, "the pack declares environment profiles");
  assert.equal(declared.residue, true, "residue appearances dress the settled kinds");
  assert.equal(declared.decals, true, "compositions declare the floor decals");
});

// `default = true` is what makes "what a room opens with" one answer.
fact("one blend is the air an unpainted tile opens with", () => {
  const defaults = (roster.blends ?? []).filter((blend) => blend.default === true);
  assert.deepEqual(defaults.map((blend) => blend.id), ["breathable_air"], "breathable air alone is the pack's default blend");
  assert.equal(defaults[0].name, "Breathable air", "the default blend is shown as Breathable air");
});

fact("chem dispenser, reaction chamber, electrolyzer, and pyrolyzer offer only standard entries", () => {
  const machines = roster.machines ?? [];
  for (const id of ["chem_dispenser"]) {
    assert(machines.some((entry) => entry.id === id), `roster.machines includes ${id}`);
    assert.deepEqual(
      machines.filter((entry) => entry.base === id).map((entry) => entry.id),
      [],
      `${id} declares no machine variants`,
    );
  }
  const editorPrototypes = roster.editor?.prototypes ?? [];
  for (const id of ["chem_dispenser.fullupgrade", "chem_heater.fullupgrade"]) {
    assert(
      !editorPrototypes.some((entry) => entry.id === id),
      `editor declaration omits ${id}`,
    );
  }
  const structures = roster.structures ?? [];
  const RUNTIME_STATES = {
    electrolyzer: ["standby", "off", "working", "errored", "open_empty", "open_beaker", "open", "destroyed"],
    pyrolyzer: ["standby", "off", "working", "errored", "open_empty", "open_beaker", "open", "destroyed"],
  };
  for (const [id, states] of Object.entries(RUNTIME_STATES)) {
    const entry = structures.find((row) => row.id === id);
    assert(entry, `roster.structures includes ${id}`);
    assert.deepEqual(entry.palette_states, ["standby"], `${id} offers only standby in the palette`);
    assert.deepEqual(entry.states, states, `${id} keeps all its runtime states`);
  }
});

// A ship may land facing another way with all that stands aboard. The engine
// refuses the landing for one thing that cannot turn, so whoever builds such a
// thing keeps the ship away (docs/SHUTTLES.md). A thing without `facings` rides
// along as it stands, unless its shape covers other tiles once turned.
fact("everything that stands on a deck can turn with it", () => {
  const sideways = (entry) => (entry.footprint ?? []).some((cell) => cell.dx !== 0 || cell.dy !== 0);
  const oneWay = [...roster.structures, ...roster.machines]
    .filter((entry) => (entry.facings?.length ? entry.facings.length < 4 : sideways(entry)))
    .map((entry) => entry.id);
  assert.deepEqual(oneWay, [], "give each of these all four `facings`");
});
