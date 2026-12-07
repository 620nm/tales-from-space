import assert from "node:assert/strict";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const pack = fileURLToPath(new URL("..", import.meta.url));
const engine = path.resolve(process.argv[2] || process.env.LUNATIC_ENGINE || path.join(pack, "../lunatic"));
const { build } = await import(pathToFileURL(path.join(engine, "pack-ui/node_modules/esbuild/lib/main.js")));
const result = await build({
  stdin: {
    contents: "export { parseAtmosphere, validBitmap } from './files-reader';",
    resolveDir: path.join(pack, "ui"),
    loader: "ts",
  },
  alias: { "@lunatic/ui": path.join(engine, "pack-ui/sdk/index.ts") },
  bundle: true, platform: "node", format: "esm", write: false,
});
const { parseAtmosphere, validBitmap } = await import(
  `data:text/javascript;base64,${Buffer.from(result.outputFiles[0].text).toString("base64")}`,
);

const atmo = (changes = {}) => JSON.stringify({
  version: 1, temperature_k: 293.15, pressure_kpa: 101.325,
  gases: [{ id: "oxygen", moles: 3 }], ...changes,
});

assert.deepEqual(parseAtmosphere(atmo()), {
  temperature_k: 293.15,
  pressure_kpa: 101.325,
  gases: [{ id: "oxygen", moles: 3 }],
});
assert.deepEqual(parseAtmosphere(atmo({ title: "Lab A", gases: [], temperature_k: 0, pressure_kpa: 0 })), {
  title: "Lab A",
  temperature_k: 0,
  pressure_kpa: 0,
  gases: [],
});

for (const invalid of [
  "", " ", "{", "{}", "null", "[]", "a".repeat(65537),
  atmo({ version: 2 }), atmo({ temperature_k: -1 }), atmo({ pressure_kpa: "1" }),
  atmo({ unknown: true }), atmo({ title: "x".repeat(161) }),
  atmo({ gases: [{ id: " ", moles: 1 }] }),
  atmo({ gases: [{ id: "x", moles: -1 }] }),
  atmo({ gases: [{ id: "x", moles: 1, extra: true }] }),
  atmo({ gases: [{ id: "x", moles: 1 }, { id: "x", moles: 2 }] }),
  atmo({ gases: Array.from({ length: 33 }, (_, i) => ({ id: String(i), moles: 1 })) }),
  atmo().replace("293.15", "1e999"),
]) assert.equal(parseAtmosphere(invalid), undefined, invalid.slice(0, 120));

const serverBitmap = {
  width: 64, height: 48,
  palette: ["#000000", "#AA0000", "#555555", "#AAAAAA", "#FFFFFF"],
  pixels: Array.from({ length: 3072 }, (_, index) => String(index % 5)).join(""),
};
assert.equal(validBitmap(serverBitmap), true);
assert.equal(validBitmap({ ...serverBitmap, pixels: "F".repeat(3072) }), false);
assert.equal(validBitmap({ ...serverBitmap, pixels: "0".repeat(3071) }), false);
assert.equal(validBitmap({ ...serverBitmap, width: 0 }), false);
assert.equal(validBitmap({ ...serverBitmap, width: 129 }), false);
assert.equal(validBitmap({ ...serverBitmap, palette: [] }), false);
assert.equal(validBitmap({ ...serverBitmap, palette: ["red"] }), false);

console.log("File reader parsers: ATMO validation and bitmap contract checks passed");
