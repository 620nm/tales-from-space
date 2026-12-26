import "./node/sdk-preamble.mjs";
import assert from "node:assert/strict";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const pack = fileURLToPath(new URL("..", import.meta.url));
const engine = path.resolve(process.argv[2] || process.env.LUNATIC_ENGINE || path.join(pack, "../lunatic"));
const { build } = await import(pathToFileURL(path.join(engine, "pack-ui/node_modules/esbuild/lib/main.js")));
const result = await build({
  stdin: {
    contents: "export { fileReader, parseAtmosphere, validBitmap } from './files-reader';",
    resolveDir: path.join(pack, "ui"),
    loader: "ts",
  },
  alias: { "@lunatic/ui": path.join(engine, "pack-ui/sdk/index.ts") },
  bundle: true, platform: "node", format: "esm", write: false,
});
const truncated = (lines) =>
  globalThis.__lunaticLocale.catalog["lunatic/tfs:ui.files.reader.truncated"].replace("{lines}", String(lines));
const { fileReader, parseAtmosphere, validBitmap } = await import(
  `data:text/javascript;base64,${Buffer.from(result.outputFiles[0].text).toString("base64")}`,
);

function nodeShape(node) {
  return {
    id: node.id,
    type: node.type,
    text: node.text,
    ...(node.class ? { class: node.class } : {}),
    ...(node.style ? { style: node.style } : {}),
    ...(node.runs ? { runs: node.runs } : {}),
  };
}

function boundedMarkdownReader(id, body, omittedLines) {
  const split = String.prototype.split;
  let materializedLines = 0;
  String.prototype.split = function (separator, limit) {
    const parts = split.call(this, separator, limit);
    if (separator === "\n") materializedLines += parts.length;
    return parts;
  };
  try {
    const nodes = fileReader(id, "md", body);
    assert.equal(nodes?.length, 384);
    assert.deepEqual(nodes?.slice(0, 383).map((node, index) => [node.id, node.text]),
      Array.from({ length: 383 }, (_, index) => [`${id}/line/${index}`, "x"]));
    assert.equal(nodes?.[383]?.id, `${id}/truncated`);
    assert.equal(nodes?.[383]?.text, truncated(omittedLines));
    assert.ok(materializedLines <= 1024,
      `${id} materialized ${materializedLines} newline-split entries`);
    return nodes;
  } finally {
    String.prototype.split = split;
  }
}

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
assert.equal(validBitmap({ ...serverBitmap, pixels: "0".repeat(3071) + "F" }), false);
assert.equal(validBitmap({ ...serverBitmap, pixels: "0".repeat(3071) + "g" }), false);
assert.equal(validBitmap({ ...serverBitmap, pixels: "0".repeat(3070) + "😀" }), false);

const maximumBitmap = {
  width: 128,
  height: 128,
  palette: Array.from({ length: 16 }, (_, index) => `#${index.toString(16).padStart(6, "0")}`),
  pixels: Array.from({ length: 16384 }, (_, index) => (index % 16).toString(16).toUpperCase()).join(""),
};
assert.equal(validBitmap(maximumBitmap), true);
const stringIterator = String.prototype[Symbol.iterator];
try {
  String.prototype[Symbol.iterator] = function* () {
    throw new Error("bitmap validation must not iterate the pixel string");
  };
  assert.equal(validBitmap(maximumBitmap), true);
} finally {
  String.prototype[Symbol.iterator] = stringIterator;
}

assert.deepEqual(fileReader("lf", "md", "# Heading")?.map(nodeShape), [{
  id: "lf/line/0", type: "text", text: "Heading", class: ["reader-line", "reader-head"],
  style: { fontSize: 20 }, runs: [{ text: "Heading" }],
}]);
const markdown = fileReader("gold", "md",
  "# Heading\r\n> quote\r\n~~~\r\n# literal\r\n~~~\r\n\r\nlast\n");
assert.deepEqual(markdown?.map(nodeShape), [
  {
    id: "gold/line/0", type: "text", text: "# Heading\r", class: ["reader-line"],
    runs: [{ text: "# Heading\r" }],
  },
  {
    id: "gold/line/1", type: "text", text: "quote\r", class: ["reader-line", "reader-quote"],
    runs: [{ text: "quote\r" }],
  },
  { id: "gold/line/2", type: "text", text: "# literal\r", class: ["reader-line", "mono"] },
  { id: "gold/line/3", type: "text", text: "\r", class: ["reader-line"], runs: [{ text: "\r" }] },
  { id: "gold/line/4", type: "text", text: "last", class: ["reader-line"], runs: [{ text: "last" }] },
  { id: "gold/line/5", type: "text", text: " ", class: ["reader-line"], runs: [{ text: " " }] },
]);

boundedMarkdownReader("stored", "x\n".repeat(4096), 3713);
boundedMarkdownReader("cap", "x\n".repeat(32768), 32385);
boundedMarkdownReader("draft", "x\n".repeat(40000), 39617);

const longPem = fileReader("long", "pem", `${"a".repeat(4106)}\nnext`, 3);
assert.deepEqual(longPem?.map((node) => node.id), ["long/access", "long/line/1", "long/truncated"]);
assert.equal(longPem?.[1]?.text, "a".repeat(4096));
assert.deepEqual(longPem?.[1]?.class, ["reader-line", "mono"]);
assert.equal(longPem?.[2]?.text, truncated(2));

console.log("File readers: bounded Markdown projection, ATMO, and bitmap checks passed");
