import "./node/sdk-preamble.mjs";
import assert from "node:assert/strict";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const pack = fileURLToPath(new URL("..", import.meta.url));
const engine = path.resolve(process.argv[2] || process.env.LUNATIC_ENGINE || path.join(pack, "../lunatic"));
const { build } = await import(pathToFileURL(path.join(engine, "pack-ui/node_modules/esbuild/lib/main.js")));
const result = await build({
  stdin: {
    contents: [
      "export { fileReader, parseAtmosphere, parseResearchDisk, researchDiskReader, validBitmap } from './files-reader';",
      "export { editorPane } from './files-editor';",
      "export { drivePane, plainCopy } from './files-drive';",
      "export { begin } from './view';",
    ].join("\n"),
    resolveDir: path.join(pack, "ui"),
    loader: "ts",
  },
  alias: { "@lunatic/ui": path.join(engine, "pack-ui/sdk/index.ts") },
  bundle: true, platform: "node", format: "esm", write: false,
});
const truncated = (lines) =>
  globalThis.__lunaticLocale.catalog["lunatic/tfs:ui.files.reader.truncated"].replace("{lines}", String(lines));
const catalog = globalThis.__lunaticLocale.catalog;
const {
  fileReader, parseAtmosphere, parseResearchDisk, researchDiskReader, validBitmap,
  editorPane, drivePane, plainCopy, begin,
} = await import(
  `data:text/javascript;base64,${Buffer.from(result.outputFiles[0].text).toString("base64")}`,
);

function walkNodes(node, out = []) {
  if (!node || typeof node !== "object") return out;
  out.push(node);
  if (Array.isArray(node.children)) {
    for (const child of node.children) walkNodes(child, out);
  }
  return out;
}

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

// ---- .rd research backup reader, editor source-tab suppression & drive icon ----
assert.deepEqual(parseResearchDisk("RD1\nroot\nstock_parts_t2:2\n\n"), {
  version: 1,
  rows: [
    { kind: "node", id: "root", rank: 1 },
    { kind: "node", id: "stock_parts_t2", rank: 2 },
  ],
});
assert.deepEqual(
  parseResearchDisk("RD1\r\nroot\r\npoints:general=999\r\nlunatic/tfs:research.ai:override\r\nroot:0\r\nCORRUPT!!!\r\n"),
  {
    version: 1,
    rows: [
      { kind: "node", id: "root", rank: 1 },
      { kind: "unrecognized", line: "points:general=999" },
      { kind: "unrecognized", line: "lunatic/tfs:research.ai:override" },
      { kind: "unrecognized", line: "root:0" },
      { kind: "unrecognized", line: "CORRUPT!!!" },
    ],
  },
);
for (const badRd of ["", "RD2\nroot\n", "AI1\nroot\n", "root\n", "a".repeat(65537)]) {
  assert.equal(parseResearchDisk(badRd), undefined, badRd.slice(0, 60));
}

const rdMixed = fileReader(
  "rd",
  "rd",
  "RD1\nroot\nstock_parts_t2:2\nunknown_future_node\npoints:general=999\nlunatic/tfs:research.ai:override\n",
);
assert.deepEqual(rdMixed?.map((node) => [node.id, node.text]), [
  ["rd/heading", catalog["lunatic/tfs:research.disk.preview_heading"]],
  ["rd/row/0", catalog["lunatic/tfs:research.node.root.name"]],
  [
    "rd/row/1",
    catalog["lunatic/tfs:research.disk.preview_node_rank"]
      .replace("{name}", catalog["lunatic/tfs:research.node.stock_parts_t2.name"])
      .replace("{rank}", "2"),
  ],
  [
    "rd/row/2",
    catalog["lunatic/tfs:research.disk.preview_unrecognized"].replace("{line}", "unknown_future_node"),
  ],
  [
    "rd/row/3",
    catalog["lunatic/tfs:research.disk.preview_unrecognized"].replace("{line}", "points:general=999"),
  ],
  [
    "rd/row/4",
    catalog["lunatic/tfs:research.disk.preview_unrecognized"].replace("{line}", "lunatic/tfs:research.ai:override"),
  ],
]);

const rdEmpty = fileReader("rd-empty", "rd", "RD1\n");
assert.deepEqual(rdEmpty?.map((node) => [node.id, node.text]), [
  ["rd-empty/heading", catalog["lunatic/tfs:research.disk.preview_heading"]],
  ["rd-empty/empty", catalog["lunatic/tfs:research.disk.preview_empty"]],
]);

const rdBad = fileReader("rd-bad", "rd", "AI1\nroot\n");
assert.deepEqual(rdBad?.map((node) => [node.id, node.text]), [
  ["rd-bad/invalid", catalog["lunatic/tfs:research.disk.preview_invalid"]],
]);

const rdTruncated = researchDiskReader("rd-cap", `RD1\n${"root\n".repeat(10)}`, 4);
assert.deepEqual(rdTruncated.map((node) => node.id), [
  "rd-cap/heading",
  "rd-cap/row/0",
  "rd-cap/row/1",
  "rd-cap/truncated",
]);
assert.equal(rdTruncated[3].text, truncated(8));

// `.rd` in editorPane: read-only chip shown, Source/Edit tab and Save/Rename suppressed.
const rdDoc = { id: 90, generation: 1, title: "programming terminal" };
const rdStoreHost = { key: "host", drive: "host", binding: "host-90", label: { plain: "terminal" }, used: 0, capacity: 65536, count: 0, count_cap: 16 };
const rdStoreMedia = { key: "media", drive: "media", binding: "media-90", label: { plain: "floppy disk" }, used: 32, capacity: 737280, count: 1, count_cap: 112 };
const rdBody = "RD1\nroot\nstock_parts_t2\n";
const rdState = {
  stores: [rdStoreHost, rdStoreMedia],
  files: [{ store: "media", binding: "media-90", uid: 7, name: "research_backup", ext: "rd", size: rdBody.length, open: true }],
  open: { binding: "media-90", store: "media", uid: 7, name: "research_backup", ext: "rd", revision: 0, body: rdBody },
  editor: { body: rdBody, read_only: false, byte_budget: 8160, markers: [], revision: 0, bound: false },
};
begin();
const rdEditor = editorPane("doc/90/1", rdDoc, rdState, true);
const rdEditorNodes = walkNodes(rdEditor);
const rdEditorIds = new Set(rdEditorNodes.map((n) => n.id));
assert.ok(rdEditorIds.has("doc/90/1/editor/read-only"), ".rd shows read-only chip");
assert.ok(rdEditorIds.has("doc/90/1/reader"), ".rd renders preview reader");
assert.ok(!rdEditorIds.has("doc/90/1/editor/mode"), ".rd suppresses Source/Edit mode tabs");
assert.ok(!rdEditorIds.has("doc/90/1/editor/save"), ".rd hides Save button");
assert.ok(!rdEditorIds.has("doc/90/1/editor/revert"), ".rd hides Revert button");
assert.ok(!rdEditorIds.has("doc/90/1/editor/name"), ".rd hides Rename field");
assert.ok(
  !rdEditorNodes.some((n) => typeof n.id === "string" && n.id.startsWith("doc/90/1/editor/body/")),
  ".rd never mounts editable source textarea",
);

// `.rd` in drivePane: uses baked `floppy_disk_dna` icon (no missing `file_rd`), copyable & deletable.
begin();
const rdDrive = drivePane("doc/90/1", rdDoc, rdState, rdStoreMedia, true, plainCopy(rdStoreHost));
const rdDriveNodes = walkNodes(rdDrive);
assert.equal(
  rdDriveNodes.find((n) => n.id === "doc/90/1/drive/media/file/0/icon")?.asset,
  "floppy_disk_dna",
  ".rd maps to existing floppy_disk_dna atlas sprite",
);
assert.ok(
  rdDriveNodes.some((n) => n.id === "doc/90/1/drive/media/file/0/copy"),
  ".rd remains copyable across drives",
);
assert.ok(
  rdDriveNodes.some((n) => n.id === "doc/90/1/drive/media/file/0/delete"),
  ".rd remains deletable when not fixed",
);

console.log("File readers: bounded Markdown projection, ATMO, bitmap, and RD backup checks passed");
