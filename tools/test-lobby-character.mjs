import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { test } from "node:test";

const engine = process.argv[2] ?? process.env.LUNATIC_ENGINE;
if (!engine) throw Error("Pass the engine checkout path.");
const { build } = await import(
  pathToFileURL(resolve(engine, "pack-ui/node_modules/esbuild/lib/main.js")),
);
const result = await build({
  stdin: {
    contents: [
      "export { default as ui } from './main';",
      "export { documents } from './documents';",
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
  documents,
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
