import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { test } from "node:test";

const engine = process.argv[2] ?? process.env.LUNATIC_ENGINE;
if (!engine) throw new Error("Set LUNATIC_ENGINE or pass the absolute engine checkout path.");

if (!globalThis.__lunaticLocale) {
  const { loadEnglishLocale } = await import("./node/locale.mjs");
  const { locale: _, ...guestView } = await loadEnglishLocale();
  globalThis.__lunaticLocale = guestView;
}

const { build } = await import(
  pathToFileURL(resolve(engine, "pack-ui/node_modules/esbuild/lib/main.js")),
);
const built = await build({
  stdin: {
    contents: [
      "export { SPEECH_LIFESPAN_MS, SPEECH_PER_SPEAKER, SPEECH_ROWS, speechOverlays, stackSpeechRows, voiceColor } from './voice';",
      "export { remoteHudScope } from './hud-scope';",
      "export { worldOverlays } from './world-overlays';",
      "export { default as styles } from './theme';",
      "export { default as ui } from './main';",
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
  SPEECH_LIFESPAN_MS,
  SPEECH_PER_SPEAKER,
  SPEECH_ROWS,
  speechOverlays,
  stackSpeechRows,
  voiceColor,
  remoteHudScope,
  worldOverlays,
  styles,
  ui,
} = await import(
  `data:text/javascript;base64,${Buffer.from(built.outputFiles[0].text).toString("base64")}`,
);

const { loadBundle } = await import(pathToFileURL(resolve(engine, "pack-ui/tests/bundle.mjs")));
const { lintStyles, lintTree } = await loadBundle("contract/lint.ts");
const { validateFixture } = await import(
  pathToFileURL(resolve(engine, "tools/ui-lab/fixtures.mjs")),
);
const fonts = JSON.parse(await readFile(new URL("../ui/fonts.json", import.meta.url), "utf8"));

function assertUniqueIds(tree, where) {
  const seen = new Set();
  const visit = (node) => {
    if (Array.isArray(node)) return node.forEach(visit);
    if (!node || typeof node !== "object") return;
    if (typeof node.id === "string") {
      assert.ok(!seen.has(node.id), `${where}: duplicate node id ${node.id}`);
      seen.add(node.id);
    }
    for (const child of node.children ?? []) visit(child);
  };
  visit(tree);
}

test("same-speaker bubbles stack vertically oldest-top to newest-bottom over one entity anchor", () => {
  const nodes = speechOverlays([
    { id: 1, sequence: 9, name: "Engineer", text: "Third" },
    { id: 1, sequence: 7, name: "Engineer", text: "First" },
    { id: 1, sequence: 8, name: "Engineer", text: "Second" },
  ]);

  assert.equal(nodes.length, 1, "one anchored column per speaker");
  const stack = nodes[0];
  assert.equal(stack.id, "speech/1");
  assert.equal(stack.type, "column");
  assert.equal(stack.anchor, "1");
  assert.deepEqual(stack.class, ["rune-stack"]);
  assert.equal(stack.expires, undefined, "expiry lives on each bubble, not the speaker column");

  const bubbles = stack.children ?? [];
  assert.deepEqual(
    bubbles.map((node) => node.id),
    ["speech/1/7", "speech/1/8", "speech/1/9"],
    "oldest bubble sits at top, newest sits at bottom nearest the bottom-center anchor",
  );
  for (const [index, bubble] of bubbles.entries()) {
    assert.equal(bubble.type, "row");
    assert.deepEqual(bubble.class, ["rune"]);
    assert.equal(bubble.anchor, undefined, "bubbles flow inside the speaker stack rather than sharing an anchor");
    assert.equal(bubble.expires, SPEECH_LIFESPAN_MS);
    assert.deepEqual(bubble.style?.motion, { name: "speech-spawn" });
    const textNode = bubble.children?.[0];
    assert.equal(textNode?.id, `speech/1/${7 + index}/text`);
    assert.equal(textNode?.style?.color, voiceColor("Engineer"));
  }
  assert.equal(bubbles[0].children?.[0]?.text, "First");
  assert.equal(bubbles[2].children?.[0]?.text, "Third");
});

test("rune-stack style declares fixed runechat width and positive vertical gap between bubbles", () => {
  const stackRule = styles.find((entry) => entry.class === "rune-stack" && !entry.state && !entry.within);
  assert.ok(stackRule, "rune-stack style rule is registered");
  assert.equal(stackRule.props.width, 168);
  assert.ok(typeof stackRule.props.gap === "number" && stackRule.props.gap > 0, "positive vertical gap prevents stroke overlap");
  assert.equal(stackRule.props.alignItems, "center");
  assert.equal(stackRule.props.pointerEvents, "none");
  assert.deepEqual(lintStyles(styles), []);
});

test("bounded per-speaker and global queues evict oldest lines while preserving other speakers", () => {
  const rows = [{ id: 1, sequence: 1, name: "Bystander", text: "bystander" }];
  for (let i = 0; i <= SPEECH_PER_SPEAKER + 1; i += 1) {
    rows.push({ id: 2, sequence: 10 + i, name: "Chatter", text: `line ${i}` });
  }

  const stacks = stackSpeechRows(rows);
  assert.deepEqual(
    stacks.map((stack) => stack.speakerId),
    [1, 2],
  );
  assert.deepEqual(
    stacks[0].rows.map((entry) => entry.text),
    ["bystander"],
    "evicting speaker 2 keeps speaker 1 intact",
  );
  assert.equal(stacks[1].rows.length, SPEECH_PER_SPEAKER);
  assert.deepEqual(
    stacks[1].rows.map((entry) => entry.text),
    ["line 2", "line 3", "line 4", "line 5"],
    "only the speaker's newest lines remain, oldest first",
  );

  // Exceeding the global SPEECH_ROWS cap drops the globally oldest rows first.
  const crowd = Array.from({ length: SPEECH_ROWS + 5 }, (_, index) => ({
    id: 100 + index,
    sequence: index + 1,
    name: `Crew ${index}`,
    text: `crowd ${index}`,
  }));
  const bounded = stackSpeechRows(crowd);
  assert.equal(bounded.length, SPEECH_ROWS);
  assert.equal(bounded[0].speakerId, 105);
  assert.equal(bounded[bounded.length - 1].speakerId, 100 + SPEECH_ROWS + 4);
});

test("equal-sequence replacement keeps its tie position after both queue evictions", () => {
  const rows = [
    { id: 1, sequence: 1, name: "One", text: "old" },
    { id: 2, sequence: 2, name: "Two", text: "global eviction" },
    { id: 1, sequence: 3, name: "One", text: "current" },
    { id: 3, sequence: 3, name: "Three", text: "three" },
    { id: 4, sequence: 3, name: "Four", text: "four" },
    { id: 1, sequence: 3, name: "One", text: "replacement" },
  ];
  for (const input of [rows, [rows[2], rows[1], rows[0], ...rows.slice(3)]]) {
    const stacks = stackSpeechRows(Object.freeze(input), 1, 3);
    assert.deepEqual(
      stacks.map(({ speakerId, rows }) => [speakerId, rows.map((line) => line.text)]),
      [[1, ["replacement"]], [3, ["three"]], [4, ["four"]]],
    );
  }
});

test("deduplication, entity departure pruning, id 0, and empty queues stay clean", () => {
  assert.deepEqual(speechOverlays(undefined), []);
  assert.deepEqual(speechOverlays([]), []);

  const deduped = speechOverlays([
    { id: 0, sequence: 3, name: "", text: "old" },
    { id: 0, sequence: 3, name: "", text: "updated" },
  ]);
  assert.equal(deduped.length, 1);
  assert.equal(deduped[0].id, "speech/0");
  assert.equal(deduped[0].anchor, "0");
  assert.equal(deduped[0].children?.length, 1);
  assert.equal(deduped[0].children?.[0]?.children?.[0]?.text, "updated");
  assert.equal(deduped[0].children?.[0]?.children?.[0]?.style?.color, voiceColor("0"));

  // Leaving removes only that speaker's overlay while remaining speakers stay stacked.
  const beforeLeave = speechOverlays([
    { id: 1, sequence: 1, name: "Alice", text: "One" },
    { id: 2, sequence: 2, name: "Bob", text: "Two" },
    { id: 1, sequence: 3, name: "Alice", text: "Three" },
  ]);
  assert.deepEqual(beforeLeave.map((node) => node.id), ["speech/1", "speech/2"]);

  const afterLeave = speechOverlays([
    { id: 2, sequence: 2, name: "Bob", text: "Two" },
  ]);
  assert.deepEqual(afterLeave.map((node) => node.id), ["speech/2"]);
  assert.deepEqual(afterLeave[0].children?.map((node) => node.id), ["speech/2/2"]);
});

test("multi-speaker interleaved rows stay separated with channels, whispers, and progress bars", () => {
  const overlays = worldOverlays({
    body: true,
    state: {
      identity: { you: 1, name: "Alice" },
      progress: [{ job: 4, sequence: 1, ms: 2000 }],
      speech: [
        { id: 1, sequence: 10, name: "Alice", text: "First" },
        { id: 2, sequence: 11, channel: "common", name: "Bob", text: "Copy that" },
        { id: 1, sequence: 12, name: "Alice", text: "quietly", whisper: true },
        { id: 2, sequence: 13, name: "Bob", text: "On my way" },
      ],
    },
  });

  assert.deepEqual(
    overlays.map((node) => [node.id, node.anchor]),
    [["progress", "1"], ["speech/1", "1"], ["speech/2", "2"]],
  );
  assertUniqueIds(overlays, "worldOverlays");

  const alice = overlays[1].children ?? [];
  assert.deepEqual(alice.map((node) => node.id), ["speech/1/10", "speech/1/12"]);
  assert.equal(alice[1].children?.[0]?.text, "(whispers) quietly");

  const bob = overlays[2].children ?? [];
  assert.deepEqual(bob.map((node) => node.id), ["speech/2/11", "speech/2/13"]);
  assert.deepEqual(
    bob[0].children?.map((node) => [node.id, node.text]),
    [["speech/2/11/chan", "[common]"], ["speech/2/11/text", "Copy that"]],
  );
  assert.notEqual(
    alice[0].children?.[0]?.style?.color,
    bob[1].children?.[0]?.style?.color,
  );
});

test("controlled speech keeps its full camera anchor and retires bounded IDs on handover", () => {
  const camera = "a".repeat(64);
  const line = { id: Number.MAX_SAFE_INTEGER, sequence: Number.MAX_SAFE_INTEGER, text: "Online" };
  const stack = (generation) => speechOverlays([line], remoteHudScope(camera, generation))[0];
  const before = stack(0xfffffffe);
  const after = stack(0xffffffff);
  assert.equal(after.anchor, `viewport:${camera}:${line.id}`);
  assert.notEqual(before.id, after.id);
  assert.ok(after.children[0].children[0].id.length <= 128);
});

test("matching speaker IDs and sequences stay local to primary and each watch window", () => {
  const line = { id: 1, sequence: 1 };
  const view = {
    version: 5,
    revision: 1,
    body: true,
    documents: {},
    log: [],
    state: {
      identity: { you: 1, name: "Alice" },
      cameras: [{ key: "a", label: "A" }, { key: "a/1", label: "B" }],
      speech: [
        { ...line, text: "Primary" },
        { ...line, camera: "a", text: "First" },
        { ...line, camera: "a/1", text: "Second" },
        { ...line, camera: "a", sequence: 8, text: "Quiet", whisper: true },
        { ...line, camera: "a/1", id: 0, text: "Log only" },
        { ...line, camera: "gone", text: "Withdrawn" },
      ],
    },
  };
  const tree = ui.render(view);
  assertUniqueIds(tree, "simultaneous speech");
  const stacks = [];
  function collect(node, windowKey) {
    const owner = node.window?.key ?? windowKey;
    if (node.class?.includes("rune-stack")) {
      stacks.push([owner, node.anchor, node.children.map((bubble) => bubble.children[0].text)]);
    }
    for (const child of node.children ?? []) collect(child, owner);
  }
  collect(tree);
  assert.deepEqual(stacks, [
    [undefined, "1", ["Primary"]],
    ["watch/a", "viewport:a:1", ["First", "(whispers) Quiet"]],
    ["watch/a/1", "viewport:a/1:1", ["Second"]],
  ]);
});

test("speech fixtures validate and render layout-clean trees across all steps", async () => {
  for (const name of ["speech-spawn", "speech-expiry", "speech-stack"]) {
    const raw = JSON.parse(
      await readFile(new URL(`../ui/fixtures/hover/${name}.json`, import.meta.url), "utf8"),
    );
    const fixture = validateFixture(raw, `hover/${name}`, "ordinary");
    const views = [fixture.view, ...fixture.steps.filter((step) => step.type === "view").map((step) => step.view)];
    for (const [index, view] of views.entries()) {
      const tree = ui.render(view);
      const where = `hover/${name}#${index}`;
      assertUniqueIds(tree, where);
      assert.deepEqual(lintTree(tree, styles, fonts), [], `${where}: layout lint is clean`);
    }
  }
});
