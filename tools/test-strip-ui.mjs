import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { test } from "node:test";

const engine = process.argv[2] ?? process.env.LUNATIC_ENGINE;
if (!engine) throw new Error("Set LUNATIC_ENGINE or pass the absolute engine checkout path.");
const { build } = await import(pathToFileURL(resolve(engine, "pack-ui/node_modules/esbuild/lib/main.js")));
const result = await build({
  stdin: {
    contents: "export { stripBody } from './documents-strip'; export { begin, event } from './view';",
    resolveDir: fileURLToPath(new URL("../ui", import.meta.url)),
    loader: "ts",
  },
  alias: { "@lunatic/ui": resolve(engine, "pack-ui/sdk/index.ts") },
  bundle: true,
  format: "esm",
  platform: "node",
  write: false,
});
globalThis.__lunaticLocale = {
  tag: "en",
  catalog: JSON.parse(await readFile(new URL("../locale/en.json", import.meta.url), "utf8")),
};
const { stripBody, begin, event } = await import(
  `data:text/javascript;base64,${Buffer.from(result.outputFiles[0].text).toString("base64")}`,
);

const doc = { id: 7, generation: 2, title: "Assistant" };

test("stripBody renders covered, worn, dress, empty, and in-flight rows with scoped actions", () => {
  begin();
  const rows = stripBody("doc/7/2", doc, {
    kind: "strip",
    wearer: "Assistant",
    busy: false,
    slots: [
      { slot: "uniform", label: "Uniform", state: "covered" },
      { slot: "suit", label: "Suit", state: "worn", item: "EVA suit", enabled: true },
      { slot: "belt", label: "Belt", state: "dress", item: "toolbelt", enabled: true },
      { slot: "back", label: "Back", state: "empty" },
      { slot: "mask", label: "Mask", state: "removing", item: "breath mask" },
    ],
  }, true);

  assert.equal(rows.length, 5);
  assert.equal(rows[0].children[1].type, "text");
  assert.equal(rows[0].children[1].text, "covered");

  assert.equal(rows[1].children[1].type, "button");
  assert.equal(rows[1].children[1].id, "doc/7/2/strip/suit");
  assert.equal(rows[1].children[1].text, "EVA suit");
  assert.deepEqual(event({ id: "doc/7/2/strip/suit", type: "activate" }).action, {
    kind: "document",
    document: 7,
    generation: 2,
    act: "strip",
    attach: "value",
    payload: { value: "suit" },
  });

  assert.equal(rows[2].children[1].type, "button");
  assert.equal(rows[2].children[1].id, "doc/7/2/dress/belt");
  assert.equal(rows[2].children[1].text, "put on toolbelt");
  assert.deepEqual(event({ id: "doc/7/2/dress/belt", type: "activate" }).action, {
    kind: "document",
    document: 7,
    generation: 2,
    act: "dress",
    attach: "value",
    payload: { value: "belt" },
  });

  assert.equal(rows[3].children[1].type, "text");
  assert.equal(rows[3].children[1].text, "empty");

  assert.equal(rows[4].children[1].type, "text");
  assert.equal(rows[4].children[1].text, "breath mask — removing…");
});

test("stripBody disables strip and dress controls when viewer is inactive or busy", () => {
  begin();
  const inactive = stripBody("doc/7/2", doc, {
    kind: "strip",
    slots: [{ slot: "suit", label: "Suit", state: "worn", item: "EVA suit", enabled: true }],
  }, false);
  assert.equal(inactive[0].children[1].disabled, true);

  begin();
  const busy = stripBody("doc/7/2", doc, {
    kind: "strip",
    busy: true,
    slots: [{ slot: "belt", label: "Belt", state: "dress", item: "toolbelt", enabled: false }],
  }, true);
  assert.equal(busy[0].children[1].disabled, true);
});
