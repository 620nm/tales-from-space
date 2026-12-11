import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { test } from "node:test";
import "../node/sdk-preamble.mjs";

const engine = process.argv[2] ?? process.env.LUNATIC_ENGINE;
if (!engine) throw new Error("Pass the engine checkout path.");
const { build } = await import(pathToFileURL(resolve(engine, "pack-ui/node_modules/esbuild/lib/main.js")));
const output = await build({
  stdin: {
    contents: [
      "export { readStaff } from './staff/model';",
      "export { selectedEntity } from './staff/live';",
      "export { liveInspector } from './staff/live/inspector';",
      "export { liveState } from './staff/live/state';",
    ].join("\n"),
    resolveDir: fileURLToPath(new URL("../../ui", import.meta.url)),
    loader: "ts",
  },
  alias: { "@lunatic/ui": resolve(engine, "pack-ui/sdk/index.ts") },
  bundle: true,
  format: "esm",
  platform: "node",
  write: false,
});
const { readStaff, selectedEntity, liveInspector, liveState } = await import(
  `data:text/javascript;base64,${Buffer.from(output.outputFiles[0].text).toString("base64")}`,
);
const source = JSON.parse(await readFile(new URL("../../ui/staff/fixtures/staff-live.json", import.meta.url)));

function dropdownLabels(node, out = []) {
  if (!node || typeof node !== "object") return out;
  if (node.type === "select" && typeof node.label === "string") out.push(node.label);
  for (const value of Object.values(node)) {
    if (Array.isArray(value)) for (const item of value) dropdownLabels(item, out);
    else if (value && typeof value === "object") dropdownLabels(value, out);
  }
  return out;
}

test("malformed inspection field is dropped, valid neighbor keeps its label", () => {
  const session = readStaff(structuredClone(source.view));
  assert(session);
  const entity = selectedEntity(session);
  assert(entity);
  const payload = {
    fields: {
      "": { type: "boolean", value: true, editable: true },
      power: { label: "Power", type: "boolean", value: false, editable: true },
    },
  };
  entity.payload = payload;
  if (session.inspector) session.inspector.payload = payload;
  liveState(session).inspector = "edit";
  const tree = liveInspector(session, entity);
  assert.deepEqual(dropdownLabels(tree), ["Power"]);
});
