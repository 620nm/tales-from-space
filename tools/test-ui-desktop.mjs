import assert from "node:assert/strict";
import { test } from "node:test";
import { resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const engine = process.argv[2] ?? process.env.LUNATIC_ENGINE;
if (!engine) throw Error("Pass the engine checkout path.");
const { loadBundle } = await import(pathToFileURL(resolve(engine, "pack-ui/tests/bundle.mjs")));
const { readoutText } = await loadBundle(fileURLToPath(new URL("../ui/labels.ts", import.meta.url)), {
  alias: { "@lunatic/ui": resolve(engine, "pack-ui/sdk/index.ts") },
});

test("readout text hides arbitrary JSON and resolves only explicit labels", () => {
  const cases = [
    ["missing", undefined, ""],
    ["object", { private: "object payload" }, ""],
    ["array", ["private array payload"], ""],
    ["number", 42, "42"],
    ["explicit label", { plain: "Explicit value" }, "Explicit value"],
  ];
  for (const [name, value, expected] of cases) {
    assert.equal(readoutText(value), expected, `${name} readout`);
  }
});
