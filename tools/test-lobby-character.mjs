import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { test } from "node:test";
import "./node/sdk-preamble.mjs";

const engine = process.argv[2] ?? process.env.LUNATIC_ENGINE;
if (!engine) throw Error("Pass the engine checkout path.");
const locale = globalThis.__lunaticLocale.catalog;
const lobbyFixture = JSON.parse(readFileSync(new URL("../ui/fixtures/lobby/lobby.json", import.meta.url), "utf8"));
const { build } = await import(
  pathToFileURL(resolve(engine, "pack-ui/node_modules/esbuild/lib/main.js")),
);
const result = await build({
  stdin: {
    contents: [
      "export { default as ui } from './main';",
      "export { begin, event } from './view';",
      "export { documents } from './documents';",
      "export { crewPanels, joinOnView } from './lobby';",
      "export {",
      "  DEFAULT_DRAFT_LIMITS,",
      "  draftLimitsOf,",
      "  draftNameFits,",
      "  draftOnView,",
      "  preparationPanels,",
      "  resetDraftSync,",
      "  serverTrim,",
      "} from './lobby-character';",
    ].join("\n"),
    resolveDir: fileURLToPath(new URL("../ui", import.meta.url)),
    loader: "ts",
  },
  alias: { "@lunatic/ui": resolve(engine, "pack-ui/sdk/index.ts") },
  bundle: true,
  format: "esm",
  platform: "node",
  write: false,
});
const {
  begin, event, documents, crewPanels, joinOnView,
  DEFAULT_DRAFT_LIMITS,
  draftLimitsOf,
  draftNameFits,
  draftOnView,
  preparationPanels,
  resetDraftSync,
  serverTrim,
} = await import(
  `data:text/javascript;base64,${Buffer.from(result.outputFiles[0].text).toString("base64")}`,
);

const flatten = (node) => [node, ...(node.children ?? []).flatMap(flatten)];

function parseEngineDraftLimitConstants() {
  const source = readFileSync(
    resolve(engine, "crates/lunatic-network/src/draft_choices.rs"),
    "utf8",
  );
  const readConst = (name) => {
    const match = source.match(new RegExp(`pub const ${name}:\\s*usize\\s*=\\s*(\\d+);`));
    assert.ok(match, `missing ${name} in crates/lunatic-network/src/draft_choices.rs`);
    return Number(match[1]);
  };
  return {
    name_max_scalars: readConst("MAX_NAME_SCALARS"),
    name_max_bytes: readConst("MAX_NAME_BYTES"),
    choices_max_bytes: readConst("MAX_CHOICES_BYTES"),
    choices_max_depth: readConst("MAX_CHOICES_DEPTH"),
    choices_max_object_keys: readConst("MAX_OBJECT_KEYS"),
    choices_max_array_len: readConst("MAX_ARRAY_LEN"),
    choices_max_key_bytes: readConst("MAX_KEY_BYTES"),
    choices_max_string_bytes: readConst("MAX_STRING_BYTES"),
  };
}

function lobbyView({
  draft = { name: "", choices: {} },
  limits,
  recordDraft = null,
} = {}) {
  return {
    version: 5,
    revision: 1,
    body: false,
    state: {
      round: {
        round: 105,
        phase: "preparing",
        remaining_seconds: 120,
        ready: 0,
        connected: 1,
        paused: false,
        waiting: true,
        fault: null,
      },
      preparation: {
        round: 105,
        revision: 0,
        draft,
        ready: false,
        can_edit: true,
        can_ready: false,
        issue: null,
        ...(limits ? { limits } : {}),
      },
      ...(recordDraft
        ? {
            packageRecord: {
              value: { version: 2, draft: recordDraft },
              persistent: true,
              fault: null,
            },
          }
        : {}),
    },
    log: [],
    documents: {
      "9": {
        id: 9,
        generation: 1,
        title: "Crew manifest",
        state: {
          document: "script",
          status: 2,
          data: {
            kind: "crew",
            fallback: "assistant",
            playing: false,
            generated_name: false,
            reply: 0,
            roles: [
              { id: "assistant", name: "Assistant", taken: 0, cap: 3 },
              { id: "engineer", name: "Engineer", taken: 0, cap: 2 },
            ],
          },
          actions: [],
        },
      },
    },
  };
}

function countedFixtureView(options) {
  const view = lobbyView(options);
  view.state.preparation.can_ready = true;
  view.documents = structuredClone(lobbyFixture.view.documents);
  const data = Object.values(view.documents)[0].state.data;
  let roleParses = 0;
  let roleVisits = 0;
  data.roles = new Proxy(data.roles, {
    get(target, property, receiver) {
      if (property === "map") roleParses++;
      if (typeof property === "string" && /^(0|[1-9][0-9]*)$/.test(property)) roleVisits++;
      return Reflect.get(target, property, receiver);
    },
  });
  return { view, counts: () => ({ roleParses, roleVisits }) };
}

function optionRows(tree, id) {
  return tree.find((node) => node.id === id)?.children ?? [];
}

test("DEFAULT_DRAFT_LIMITS matches crates/lunatic-network/src/draft_choices.rs with zero drift", () => {
  const engineLimits = parseEngineDraftLimitConstants();
  assert.deepEqual(DEFAULT_DRAFT_LIMITS, engineLimits);
});

test("serverTrim and draftNameFits match Rust str::trim and valid_name at Unicode and byte edges", () => {
  // U+FEFF (BOM): NOT trimmed by Rust str::trim(), valid non-empty name.
  assert.equal(serverTrim("\uFEFF"), "\uFEFF");
  assert.equal(draftNameFits(serverTrim("\uFEFF")), true);

  // U+0085 (NEL): trimmed at edges by Rust str::trim(); rejected as C1 control if internal.
  assert.equal(serverTrim("\u0085"), "");
  assert.equal(draftNameFits(serverTrim("\u0085")), false);
  assert.equal(serverTrim("\u0085Ada\u0085"), "Ada");
  assert.equal(draftNameFits(serverTrim("\u0085Ada\u0085")), true);
  assert.equal(serverTrim("a\u0085b"), "a\u0085b");
  assert.equal(draftNameFits(serverTrim("a\u0085b")), false);

  // U+200B (ZWSP): NOT trimmed; U+00A0 (NBSP): trimmed at edges.
  assert.equal(serverTrim("\u200B"), "\u200B");
  assert.equal(draftNameFits(serverTrim("\u200B")), true);
  assert.equal(serverTrim("\u00A0"), "");
  assert.equal(draftNameFits(serverTrim("\u00A0")), false);
  assert.equal(serverTrim("\u00A0Ada\u00A0"), "Ada");
  assert.equal(draftNameFits(serverTrim("\u00A0Ada\u00A0")), true);

  // Boundary lengths: 64 vs 65 scalars and 256 vs 257 UTF-8 bytes.
  assert.equal(draftNameFits("a".repeat(64)), true);
  assert.equal(draftNameFits("a".repeat(65)), false);
  const emoji64 = "😀".repeat(64);
  assert.equal([...emoji64].length, 64);
  assert.equal(Buffer.byteLength(emoji64, "utf8"), 256);
  assert.equal(draftNameFits(emoji64), true);
  const emoji65 = "😀".repeat(65);
  assert.equal(draftNameFits(emoji65), false);
  const bytes257 = `${"😀".repeat(63)}aaaaa`;
  assert.equal(Buffer.byteLength(bytes257, "utf8"), 257);
  assert.equal(draftNameFits(bytes257), false);
});

test("characterEditor empty-name hint uses serverTrim for U+FEFF and U+0085", () => {
  const hasEmptyHint = (name) =>
    preparationPanels(lobbyView({ draft: { name, choices: {} } }))
      .flatMap(flatten)
      .some((node) => node.id === "preparation/name-empty");

  assert.equal(hasEmptyHint(""), true);
  assert.equal(hasEmptyHint("\u0085"), true, "NEL alone trims empty on server");
  assert.equal(hasEmptyHint("\u00A0"), true, "NBSP alone trims empty on server");
  assert.equal(hasEmptyHint("\uFEFF"), false, "BOM is not trimmed on server");
  assert.equal(hasEmptyHint("\u200B"), false, "ZWSP is not trimmed on server");
});

test("preparation parses the real crew roster once and preserves role order and controls", () => {
  const { view, counts } = countedFixtureView({
    draft: { name: "Ada", choices: { ranked: ["medic", "captain"], fallback: true } },
  });
  const tree = preparationPanels(view).flatMap(flatten);
  assert.deepEqual(counts(), { roleParses: 1, roleVisits: 5 });

  const rankedNames = tree
    .filter((node) => /^preparation\/ranked\/[^/]+\/name$/.test(node.id))
    .map((node) => [node.id, node.text]);
  assert.deepEqual(rankedNames, [
    ["preparation/ranked/medic/name", "Medical Doctor"],
    ["preparation/ranked/captain/name", "Captain"],
  ]);
  const add = tree.find((node) => node.id === "preparation/add");
  assert.deepEqual(optionRows(tree, "preparation/add").map(({ value, text }) => [value, text]), [
    ["", locale["lunatic/tfs:ui.lobby.rank_add"]],
    ["assistant", "Assistant"],
    ["engineer", "Station Engineer"],
    ["security", "Security Officer"],
  ]);
  assert.equal(add?.value, "");
  assert.equal(add?.disabled, undefined);
  const fallback = tree.find((node) => node.id === "preparation/fallback");
  assert.deepEqual(optionRows(tree, "preparation/fallback").map(({ value, text }) => [value, text]), [
    ["__lobby__", locale["lunatic/tfs:ui.lobby.fallback_lobby"]],
    ["assistant", locale["lunatic/tfs:ui.lobby.fallback_job"].replace("{job}", "Assistant")],
  ]);
  assert.equal(fallback?.value, "assistant");
  assert.equal(fallback?.disabled, undefined);
  assert.equal(tree.find((node) => node.id === "preparation/ranked/medic/up")?.disabled, true);
  assert.equal(tree.find((node) => node.id === "preparation/ranked/medic/down")?.disabled, undefined);
  assert.equal(tree.find((node) => node.id === "preparation/ranked/captain/up")?.disabled, undefined);
  assert.equal(tree.find((node) => node.id === "preparation/ranked/captain/down")?.disabled, true);
});

test("the board filters unavailable ranked jobs and a disabled fallback on restore, display and edit", () => {
  resetDraftSync();
  const draft = { name: "Ada", choices: { ranked: ["ai", "engineer", "captain"], fallback: true } };
  const view = lobbyView({ recordDraft: draft });
  view.documents["9"].state.data.fallback = "";
  view.documents["9"].state.data.roles = [
    { id: "assistant", name: "Assistant", taken: 0 },
    { id: "engineer", name: "Engineer", taken: 0, cap: 2 },
    { id: "captain", name: "Captain", taken: 0, cap: 1 },
  ];
  assert.deepEqual(draftOnView(view)?.draft.choices, { ranked: ["engineer", "captain"], fallback: false });

  view.state.preparation.draft = draft;
  view.state.preparation.revision++;
  begin();
  const tree = preparationPanels(view).flatMap(flatten);
  assert.ok(!tree.some((node) => node.id === "preparation/ranked/ai"));
  assert.deepEqual(optionRows(tree, "preparation/fallback").map((row) => row.value), ["__lobby__"]);
  assert.equal(tree.find((node) => node.id === "preparation/fallback")?.disabled, true);
  assert.equal(event({ id: "preparation/fallback", type: "change", value: "assistant" }, view).action, undefined);
  assert.equal(event({ id: "preparation/add", type: "change", value: "ai" }, view).action, undefined);
  assert.deepEqual(event({ id: "preparation/ranked/engineer/remove" }, view).action?.draft, {
    name: "Ada", choices: { ranked: ["captain"], fallback: false },
  });
  resetDraftSync();
});

test("a custom fallback can be selected and restored without offering it as a ranked job", () => {
  resetDraftSync();
  const view = lobbyView();
  const crew = view.documents["9"].state.data;
  crew.fallback = "reserve";
  begin();
  const tree = preparationPanels(view).flatMap(flatten);
  const fallback = tree.find((node) => node.id === "preparation/fallback");
  assert.equal(fallback?.disabled, undefined);
  assert.deepEqual(optionRows(tree, "preparation/fallback").map(({ value, text }) => [value, text]), [
    ["__lobby__", locale["lunatic/tfs:ui.lobby.fallback_lobby"]],
    ["reserve", locale["lunatic/tfs:ui.lobby.fallback_job"].replace("{job}", "reserve")],
  ]);
  assert.ok(!optionRows(tree, "preparation/add").some((row) => row.value === "reserve"));
  event({ id: "preparation/fallback", type: "change", value: "reserve" }, view);
  assert.deepEqual(event({ id: "preparation/name", type: "change", value: "Ada" }, view).action?.draft, {
    name: "Ada", choices: { ranked: [], fallback: true },
  });

  resetDraftSync();
  const stored = lobbyView({ recordDraft: {
    name: "Ada", choices: { ranked: ["reserve", "engineer"], fallback: true },
  } });
  stored.documents["9"].state.data.fallback = "reserve";
  const offer = draftOnView(stored);
  assert.deepEqual(offer?.draft.choices, { ranked: ["engineer"], fallback: true });
  stored.state.preparation.draft = offer.draft;
  stored.state.preparation.revision++;
  assert.equal(draftOnView(stored), undefined, "the saved ranking survives the filtered restore");
  resetDraftSync();
});

test("late join retries only while the updated board still offers the role", () => {
  const view = structuredClone(lobbyFixture.view);
  const doc = view.documents["1"];
  doc.state.data.roles.push({ id: "ai", name: "Station AI", taken: 0, cap: 1 });
  begin();
  crewPanels(view);
  assert.equal(event({ id: "job/ai" }, view).action?.payload.value, "ai");
  doc.state.data.roles.pop();
  doc.generation++;
  assert.equal(joinOnView(view), undefined);
  assert.equal(event({ id: "job/assistant" }, view).action?.payload.value, "assistant");
  doc.generation++;
  assert.equal(joinOnView(view)?.payload.value, "assistant");
  doc.generation++;
  assert.equal(joinOnView(view), undefined);
});

test("restoring on a restricted map preserves preferences for the next map until an edit", () => {
  resetDraftSync();
  const draft = { name: "Ada", choices: { ranked: ["ai", "engineer"], fallback: true } };
  const view = lobbyView({ recordDraft: draft });
  const prep = view.state.preparation;
  const crew = view.documents["9"].state.data;
  crew.fallback = "";
  const offer = draftOnView(view);
  assert.deepEqual(offer?.draft.choices, { ranked: ["engineer"], fallback: false });
  prep.draft = offer.draft;
  prep.revision++;
  assert.equal(draftOnView(view), undefined, "accepting the filtered restore does not rewrite device preferences");
  prep.ready = true;
  assert.equal(draftOnView(view), undefined, "ready leaves the restored preferences intact");
  prep.ready = false;
  prep.draft = { name: "", choices: {} };
  prep.revision = 0;
  prep.round = ++view.state.round.round;
  crew.fallback = "assistant";
  crew.roles.push({ id: "ai", name: "Station AI", taken: 0, cap: 1 });
  assert.deepEqual(draftOnView(view)?.draft, draft, "the next map can offer AI and Assistant again");
  prep.draft = { name: "Ada", choices: { ranked: ["assistant"], fallback: false } };
  prep.revision = 1;
  assert.deepEqual(draftOnView(view)?.value?.draft, prep.draft, "a different first draft still saves");
  resetDraftSync();
});

test("ranking controls read once at render and reread the active draft for each edit", () => {
  const jobs = Array.from({ length: 64 }, (_, i) => "job" + i);
  let reads = 0;
  const ranked = new Proxy(jobs.slice(), {
    get(target, key, receiver) {
      if (typeof key === "string" && /^\d+$/.test(key)) reads++;
      return Reflect.get(target, key, receiver);
    },
  });
  const view = lobbyView({ draft: { name: "Ada", choices: { ranked, fallback: true } } });
  view.documents["9"].state.data.roles = [...jobs, "later"].map((id) => ({ id, name: id, taken: 0 }));
  begin();
  preparationPanels(view);
  assert.equal(reads, jobs.length);
  view.state.preparation.revision++;
  view.state.preparation.round++;
  view.state.preparation.draft.name = "Bert";
  view.state.preparation.draft.choices.fallback = false;
  ranked[0] = "later";
  let edits = 0;
  for (const [index, op, to] of [[0, "up", 0], [63, "down", 63], [1, "up", 0], [2, "down", 3], [5, "remove", null], [1, "up", 0]]) {
    const next = jobs.slice();
    next[0] = "later";
    if (to === null) next.splice(index, 1);
    else [next[index], next[to]] = [next[to], next[index]];
    const id = "preparation/ranked/" + jobs[index] + "/" + op;
    assert.deepEqual(event({ id }, view).action, {
      kind: "character_draft", round: 106, revision: 1,
      draft: { name: "Bert", choices: { fallback: false, ranked: next } },
    });
    edits++;
    assert.equal(reads, jobs.length * (1 + edits));
  }
  begin();
  assert.equal(event({ id: "preparation/ranked/job1/up" }).action, undefined);
});

test("one roster validates and renders local roles across name blur and a queued reorder", () => {
  resetDraftSync();
  const { view, counts } = countedFixtureView();
  begin();
  preparationPanels(view);
  for (const value of ["medic", "captain"]) {
    assert.equal(event({ id: "preparation/add", type: "change", value }, view).action, undefined);
  }
  const before = counts();
  begin();
  preparationPanels(view);
  assert.deepEqual(counts(), { roleParses: before.roleParses + 1, roleVisits: before.roleVisits + 5 });
  const name = event({ id: "preparation/name", type: "change", value: "Ada" }, view).action;
  assert.deepEqual(name?.draft?.choices?.ranked, ["medic", "captain"]);
  const reordered = event({ id: "preparation/ranked/captain/up" }, view).action;
  assert.deepEqual(reordered?.draft, {
    name: "Ada", choices: { fallback: false, ranked: ["captain", "medic"] },
  });
  resetDraftSync();
});

test("saved draft checks reuse one roster and keep refusals ordered", () => {
  const invalidSaved = { name: "\u0000", choices: { ranked: ["security"], fallback: true } };
  const rendered = countedFixtureView({ recordDraft: invalidSaved });
  const tree = preparationPanels(rendered.view).flatMap(flatten);
  assert.deepEqual(rendered.counts(), { roleParses: 1, roleVisits: 5 });
  assert.ok(tree.some((node) => node.id === "preparation/saved-unusable"));

  resetDraftSync();
  const noRecord = countedFixtureView();
  assert.equal(draftOnView(noRecord.view), undefined);
  assert.deepEqual(noRecord.counts(), { roleParses: 0, roleVisits: 0 });

  resetDraftSync();
  const restorable = countedFixtureView({
    recordDraft: {
      name: "Ada",
      choices: { ranked: ["security", "captain", "not-a-role", "security"], fallback: true },
    },
  });
  const command = draftOnView(restorable.view);
  assert.deepEqual(restorable.counts(), { roleParses: 1, roleVisits: 5 });
  assert.equal(command?.kind, "character_draft");
  assert.deepEqual(command?.draft, {
    name: "Ada",
    choices: { fallback: true, ranked: ["security", "captain"] },
  });

  resetDraftSync();
  const refused = countedFixtureView({ recordDraft: invalidSaved });
  assert.equal(draftOnView(refused.view), undefined);
  assert.deepEqual(refused.counts(), { roleParses: 1, roleVisits: 5 });
});

test("restorableDraft obeys disclosed prep.limits rather than hardcoded bounds", () => {
  const tight = {
    ...DEFAULT_DRAFT_LIMITS,
    name_max_scalars: 4,
    name_max_bytes: 8,
    choices_max_array_len: 1,
  };
  assert.deepEqual(draftLimitsOf({ limits: tight }), tight);

  resetDraftSync();
  const rejectedName = lobbyView({
    limits: tight,
    recordDraft: { name: "Alice", choices: { fallback: false, ranked: ["engineer"] } },
  });
  assert.equal(draftOnView(rejectedName), undefined, "5-scalar name exceeds disclosed limit 4");

  resetDraftSync();
  const rejectedRanked = lobbyView({
    limits: tight,
    recordDraft: {
      name: "Ada",
      choices: { fallback: false, ranked: ["engineer", "assistant"] },
    },
  });
  assert.equal(draftOnView(rejectedRanked), undefined, "2 ranked roles exceed disclosed array len 1");

  resetDraftSync();
  const accepted = lobbyView({
    limits: tight,
    recordDraft: { name: "Ada", choices: { fallback: false, ranked: ["engineer"] } },
  });
  const cmd = draftOnView(accepted);
  assert.equal(cmd?.kind, "character_draft");
  assert.equal(cmd?.draft?.name, "Ada");
  assert.deepEqual(cmd?.draft?.choices, { fallback: false, ranked: ["engineer"] });
});

test("documents prefers engine doc.title over data.title with legacy fallback", () => {
  const makeView = (title) => ({
    body: true,
    state: {},
    documents: {
      "4": {
        id: 4,
        generation: 2,
        title,
        state: {
          document: "script",
          status: 2,
          channel: "observe",
          data: {
            title: { keyed: { reference: { pack: "lunatic/tfs:observe.title" }, args: [] } },
          },
          actions: [],
        },
      },
    },
  });

  const engineTitled = documents(makeView("Observer"));
  assert.equal(engineTitled.length, 1);
  assert.equal(engineTitled[0].window.title, "Observer");

  const legacyFallback = documents(makeView(""));
  assert.equal(legacyFallback.length, 1);
  assert.equal(legacyFallback[0].window.title, "Observe");
});
