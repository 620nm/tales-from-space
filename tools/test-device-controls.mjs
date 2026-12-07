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
    contents: "export { setpointDisplay } from './documents-modules';",
    resolveDir: fileURLToPath(new URL("../ui", import.meta.url)),
    loader: "ts",
  },
  alias: { "@lunatic/ui": resolve(engine, "pack-ui/sdk/index.ts") },
  bundle: true, format: "esm", platform: "node", write: false,
});
globalThis.__lunaticLocale = {
  tag: "en",
  catalog: JSON.parse(await readFile(new URL("../locale/en.json", import.meta.url), "utf8")),
};
const { setpointDisplay } = await import(
  `data:text/javascript;base64,${Buffer.from(result.outputFiles[0].text).toString("base64")}`,
);
const base = { field: "p/x", label: { plain: "X" }, unit: "kPa", value: 0.79, step: 0.05 };

test("setpointDisplay scales displayed values and converts typed values back to stored units", () => {
  const display = setpointDisplay({
    ...base, unit: "", min: 0, max: 1, decimals: 0, shown: { scale: 100, unit: "%" },
  });
  assert.equal(display.spell(0.79), "79");
  assert.equal(display.unit, "%");
  assert.equal(display.stored(50), 0.5);
  assert.equal(display.range, "0 – 100 %");
});

test("setpointDisplay handles one-sided, unbounded, non-finite bounds, and non-positive scales", () => {
  const floorOnly = setpointDisplay({ ...base, min: 0, decimals: 2 });
  assert.equal(floorOnly.range, "from 0.00 kPa");
  const ceilingOnly = setpointDisplay({ ...base, max: 500, decimals: 1 });
  assert.equal(ceilingOnly.range, "up to 500.0 kPa");
  const unbounded = setpointDisplay({ ...base });
  assert.equal(unbounded.range, null);
  const nonFinite = setpointDisplay({ ...base, min: Number.NaN, max: Number.POSITIVE_INFINITY });
  assert.equal(nonFinite.range, null);
  const badScale = setpointDisplay({ ...base, decimals: 2, shown: { scale: 0, unit: "u" } });
  assert.equal(badScale.spell(1.5), "1.50");
  assert.equal(badScale.stored(1.5), 1.5);
  const nanScale = setpointDisplay({ ...base, decimals: 1, shown: { scale: Number.NaN, unit: "u" } });
  assert.equal(nanScale.spell(2), "2.0");
  assert.equal(nanScale.stored(2), 2);
});
