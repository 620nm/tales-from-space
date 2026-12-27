import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const pack = fileURLToPath(new URL("..", import.meta.url));
const engine = path.resolve(process.argv[2] || process.env.LUNATIC_ENGINE || path.join(pack, "../lunatic"));
const sourcePath = path.join(pack, "reference/text/blood-type-compatibility.md");
const source = await readFile(sourcePath, "utf8");
const { build } = await import(pathToFileURL(path.join(engine, "pack-ui/node_modules/esbuild/lib/main.js")));
const MAX_INPUT_BYTES = 8192;
const MAX_TOKENS = 1024;
const markupPath = path.join(pack, "ui/writing-markup.ts");
const markupSource = await readFile(markupPath, "utf8");
function instrumentTokens(configuredSource) {
  const tokenizerStart = "function tokenize(source: string): Token[] | undefined {";
  assert.ok(configuredSource.includes(tokenizerStart), "the test transform finds the production tokenizer");
  const instrumentedSource = configuredSource.replace(
    tokenizerStart,
    `let writingMarkupTokenizeCalls = 0;\n${tokenizerStart}\n  writingMarkupTokenizeCalls++;`,
  );
  assert.notEqual(instrumentedSource, configuredSource, "the test transform instruments the production tokenizer");
  return `${instrumentedSource}\nexport { tokenize };\nexport const tokenizeCalls = () => writingMarkupTokenizeCalls;\nexport const resetTokenizeCalls = () => { writingMarkupTokenizeCalls = 0; };`;
}
async function loadMarkupWithTokenLimit(tokenLimit) {
  const limitSetting = "const MAX_TOKENS = 1024;";
  assert.ok(markupSource.includes(limitSetting), "the test transform finds the tokenizer limit");
  const configuredSource = tokenLimit === MAX_TOKENS
    ? markupSource
    : markupSource.replace(limitSetting, `const MAX_TOKENS = ${tokenLimit};`);
  if (tokenLimit !== MAX_TOKENS) {
    assert.notEqual(configuredSource, markupSource, "the test transform raises the tokenizer limit");
  }
  const bundle = await build({
    stdin: {
      contents: instrumentTokens(configuredSource),
      loader: "ts",
      resolveDir: path.dirname(markupPath),
      sourcefile: path.basename(markupPath),
    },
    bundle: true, platform: "node", format: "esm", write: false,
  });
  return import(`data:text/javascript;base64,${Buffer.from(bundle.outputFiles[0].text).toString("base64")}`);
}
async function loadWritingText() {
  const writingPath = path.join(pack, "ui/writing-text.ts");
  const writingSource = await readFile(writingPath, "utf8");
  const lengthStart = "export function utf8Length(value: string): number {";
  const markdownStart = "function markdownText(id: string, fragments: WritingFragment[], classes: string[], nodeLimit = NODE_LIMIT): FlowingText {";
  assert.ok(writingSource.includes(lengthStart), "the test transform finds production UTF-8 accounting");
  assert.ok(writingSource.includes(markdownStart), "the test transform finds production Markdown projection");
  const instrumentedSource = writingSource
    .replace(lengthStart, `let writingUtf8LengthCalls = 0;\n${lengthStart}\n  writingUtf8LengthCalls++;`)
    .replace(markdownStart, `let writingMarkdownTextCalls = 0;\n${markdownStart}\n  writingMarkdownTextCalls++;`);
  assert.notEqual(instrumentedSource, writingSource, "the test transform instruments production preview work");
  const bundle = await build({
    stdin: {
      contents: `export * from "./writing-text";\nexport { faxBody } from "./documents-fax";\nexport { copierBody } from "./documents-copier";`,
      loader: "ts",
      resolveDir: path.dirname(writingPath),
      sourcefile: "writing-preview-test.ts",
    },
    plugins: [{
      name: "writing-preview-instrumentation",
      setup(plugin) {
        plugin.onLoad({ filter: /[/\\]writing-text\.ts$/ }, () => ({
          contents: `${instrumentedSource}\nexport { sweepHudCaches } from "./hud-scope";\nexport { tokenizeCalls, resetTokenizeCalls } from "./writing-markup";\nexport { fragmentList, markdownText as testMarkdownText, tableProjection as testTableProjection, Stack as testStack };\nexport const writingCounters = () => ({ utf8LengthCalls: writingUtf8LengthCalls, markdownTextCalls: writingMarkdownTextCalls });\nexport const resetWritingCounters = () => { writingUtf8LengthCalls = 0; writingMarkdownTextCalls = 0; };`,
          loader: "ts",
          resolveDir: path.dirname(writingPath),
        }));
        plugin.onLoad({ filter: /[/\\]writing-markup\.ts$/ }, () => ({
          contents: instrumentTokens(markupSource),
          loader: "ts",
          resolveDir: path.dirname(markupPath),
        }));
      },
    }],
    alias: { "@lunatic/ui": path.join(engine, "pack-ui/sdk/index.ts") },
    bundle: true, platform: "node", format: "esm", write: false,
  });
  return import(`data:text/javascript;base64,${Buffer.from(bundle.outputFiles[0].text).toString("base64")}`);
}
const [markup, liftedMarkup] = await Promise.all([
  loadMarkupWithTokenLimit(MAX_TOKENS),
  loadMarkupWithTokenLimit(MAX_TOKENS * 2),
]);
const { parseWritingMarkup } = markup;

markup.resetTokenizeCalls();
const parsed = parseWritingMarkup(source);
assert.equal(markup.tokenizeCalls(), 1, "a valid table uses one full production tokenization");
assert.ok(parsed);
assert.equal(parsed.heading, "Blood Type Compatibility");
assert.equal(parsed.caption, "Donor");
assert.deepEqual(parsed.columns, ["Receiver", "A+", "A-", "B+", "B-", "AB+", "AB-", "O+", "O-", "L", "U"]);
assert.deepEqual(parsed.rows, [
  ["A+", "✓", "✓", "", "", "", "", "✓", "✓", "", ""],
  ["A-", "", "✓", "", "", "", "", "", "✓", "", ""],
  ["B+", "", "", "✓", "✓", "", "", "✓", "✓", "", ""],
  ["B-", "", "", "", "✓", "", "", "", "✓", "", ""],
  ["AB+", "✓", "✓", "✓", "✓", "✓", "✓", "✓", "✓", "", ""],
  ["AB-", "", "✓", "", "✓", "", "✓", "", "✓", "", ""],
  ["O+", "", "", "", "", "", "", "✓", "✓", "", ""],
  ["O-", "", "", "", "", "", "", "", "✓", "", ""],
  ["L", "", "", "", "", "", "", "", "", "✓", ""],
  ["U", "✓", "✓", "✓", "✓", "✓", "✓", "✓", "✓", "✓", "✓"],
]);
assert.deepEqual(parsed.paragraphs, [
  "Blood types not written above can only receive from the same blood type.",
  "Certain species do not have blood.",
]);

const alternateSource = source
  .replace("Blood Type Compatibility", "Crew Schedule")
  .replaceAll("Donor", "Across")
  .replaceAll("Receiver", "Down")
  .replaceAll("A+", "North");
markup.resetTokenizeCalls();
const alternate = parseWritingMarkup(alternateSource);
assert.equal(markup.tokenizeCalls(), 1, "a renamed valid table still uses one tokenization");
assert.ok(alternate);
assert.equal(alternate.heading, "Crew Schedule");
assert.equal(alternate.caption, "Across");
assert.equal(alternate.columns[0], "Down");
assert.equal(alternate.columns[1], "North");
assert.equal(alternate.rows[0][0], "North");

const firstRowStart = source.indexOf("<tr>");
const firstRowClose = source.indexOf("</tr>", firstRowStart);
assert.notEqual(firstRowStart, -1);
assert.notEqual(firstRowClose, -1);
const firstRowEnd = firstRowClose + "</tr>".length;
const firstRow = source.slice(firstRowStart, firstRowEnd);
const lastHeaderCell = '<td style="background-color: red; color: white;">U</td>';
assert.ok(source.includes(lastHeaderCell));

const nineParagraphs = source.slice(0, source.indexOf("\n\tBlood types"))
  + "\n\n" + Array.from({ length: 9 }, (_, index) => `Note ${index + 1}.`).join("\n");
const extraDataRow = `<tr>${"<td></td>".repeat(11)}</tr>`;
const overTokenBudget = source.replace("</tbody>", `${extraDataRow.repeat(22)}</tbody>`);
assert.notEqual(overTokenBudget, source, "extra well-formed rows expand the table");
assert.ok(Buffer.byteLength(overTokenBudget, "utf8") <= MAX_INPUT_BYTES,
  "the over-token fixture stays below the input byte limit");
assert.equal(markup.tokenize(overTokenBudget), undefined,
  "the default tokenizer cap rejects the well-formed expanded table");
const liftedTokens = liftedMarkup.tokenize(overTokenBudget);
assert.ok(Array.isArray(liftedTokens), "raising the cap allows tokenization to finish");
assert.ok(liftedTokens.length > MAX_TOKENS,
  "the expanded table exceeds MAX_TOKENS before document grammar limits run");

for (const malformed of [
  "# Ordinary Markdown\nNo HTML table here.",
  `<article>${source}</article>`,
  source.replace("</h2>", "</table>"),
  source.replace("<table style=", '<table onclick="run()" style='),
  source.replace('border="1"', 'border="1'),
  source.replace('border="1"', 'border="1" width="100%"'),
  source.replace('width="25px" height="25px"', 'width="25px"height="25px"'),
  source.replace("<tbody>", '<tbody class="unknown">'),
  source.replace("</tr>", "</tbody></tr>"),
  source.replace(lastHeaderCell, `${lastHeaderCell}<td></td>`),
  source.replace('colspan="10"', 'colspan="13"'),
  source.replace('rowspan="10"', 'rowspan="9"'),
  source.replace("</td>", "<strong>nested</strong></td>"),
  source.replace("</tbody>", "</table>"),
  source.replace("<br/>", "<br/><script>run()</script>"),
  `${source}<td`,
  source.replace("<h2>Blood Type Compatibility</h2>", `<h2>${"x".repeat(513)}</h2>`),
  source.replace('style="text-align:center;"', `style="${"x".repeat(129)}"`),
  nineParagraphs,
  source.replace("</tbody>", `${firstRow}</tbody>`),
  source + "\ud800",
  "x".repeat(8193),
]) {
  assert.equal(parseWritingMarkup(malformed), undefined);
}

for (const prose of [
  "# Ordinary Markdown\nNo HTML table here.",
  "A note mentioning <table> after ordinary prose.",
  "\\<h2>escaped markup is text</h2>",
  "&lt;h2&gt;escaped markup is text&lt;/h2&gt;",
]) {
  markup.resetTokenizeCalls();
  assert.equal(parseWritingMarkup(prose), undefined);
  assert.equal(markup.tokenizeCalls(), 0, "ordinary or escaped prose skips production tokenization");
}
for (const malformedHeading of [
  '<h2 class="unknown">Heading</h2>',
  "  <h2>Incomplete heading",
  "<h2x>Not a heading</h2x>",
]) {
  markup.resetTokenizeCalls();
  assert.equal(parseWritingMarkup(malformedHeading), undefined);
  assert.equal(
    markup.tokenizeCalls(),
    malformedHeading.startsWith("<h2x") ? 0 : 1,
    "candidate heading prefixes keep full grammar validation",
  );
}

const bloodTypeFixtures = [
  ["document-blood-types.json", ["view", "documents", "1", "state", "data", "committed", 0, "text"]],
  ["document-blood-types-narrow.json", ["view", "documents", "1", "state", "data", "committed", 0, "text"]],
  ["document-blood-types-appended.json", ["view", "documents", "1", "state", "data", "committed", 0, "text"]],
  ["document-blood-types-copier.json", ["view", "documents", "3", "state", "data", "original", 0, "text"]],
  ["document-blood-types-fax.json", ["view", "documents", "2", "state", "data", "loadedpaper", 0, "text"]],
  ["document-blood-types-file.json", ["view", "documents", "1", "state", "open", "fragments", 0, "text"]],
];
const at = (value, parts) => parts.reduce((cur, key) => cur?.[key], value);
for (const [name, parts] of bloodTypeFixtures) {
  const fixture = JSON.parse(await readFile(path.join(pack, "ui/fixtures/document", name), "utf8"));
  assert.equal(at(fixture, parts), source, `${name} embeds the pinned source bytes`);
  if (name === "document-blood-types-file.json") {
    assert.equal(at(fixture, ["view", "documents", "1", "state", "open", "body"]), source);
  }
  if (name === "document-blood-types-appended.json") {
    assert.equal(
      at(fixture, ["view", "documents", "1", "state", "data", "committed", 1, "text"]),
      "\n\nSupplemental note: Keep the recipient card beside the transfusion record.",
    );
  }
}

const writing = await loadWritingText();
const paperFragmentsFixture = JSON.parse(await readFile(
  path.join(pack, "ui/fixtures/document/document-paper-fragments.json"),
  "utf8",
));
const ordinaryFragments = at(
  paperFragmentsFixture,
  ["view", "documents", "1", "state", "data", "committed"],
);
assert.equal(ordinaryFragments.length, 2, "the Markdown fixture has two independent fragments");
const paperId = "test/paper";
const paperClasses = ["paper-line", "paper-committed"];
writing.resetWritingCounters();
const ordinaryPreview = writing.writingPreview(paperId, ordinaryFragments);
const ordinaryCounters = writing.writingCounters();
const ordinaryExpected = writing.testMarkdownText(
  paperId,
  writing.fragmentList(ordinaryFragments),
  paperClasses,
).nodes;
assert.deepEqual(ordinaryPreview, ordinaryExpected, "ordinary production preview keeps its complete Markdown tree");
assert.equal(ordinaryCounters.markdownTextCalls, 1, "ordinary prose builds only its final Markdown projection");
assert.equal(
  ordinaryCounters.utf8LengthCalls,
  ordinaryFragments.length,
  "short fragments need only one UTF-8 sizing pass at admission",
);

// Exercise a fresh guest parse on every render, including revisions that
// reuse an existing ID. Only the inert committed part may be reused.
const sheet = JSON.parse(JSON.stringify(ordinaryFragments));
function projectSheet(scopeKey, expectedCalls, source = sheet, tokens = 0) {
  const key = "test/cached-paper/4";
  const previewId = `${key}/paper/committed`;
  const expected = writing.writingPreview(previewId, source);
  writing.resetWritingCounters();
  writing.resetTokenizeCalls();
  const preview = writing.cachedWritingPreview(scopeKey, previewId, JSON.parse(JSON.stringify(source)));
  assert.deepEqual(preview, expected, "cached paper must match a fresh projection");
  assert.equal(writing.tokenizeCalls(), tokens);
  assert.equal(writing.writingCounters().markdownTextCalls, expectedCalls);
  if (!expectedCalls) assert.equal(writing.writingCounters().utf8LengthCalls, 0);
}
projectSheet("main", 1);
writing.finishPaperPreviews();
projectSheet("main", 0);

const faxFixture = JSON.parse(await readFile(
  path.join(pack, "ui/fixtures/document/document-blood-types-fax.json"),
  "utf8",
));
const faxState = at(faxFixture, ["view", "documents", "2", "state", "data"]);
const copierFixture = JSON.parse(await readFile(
  path.join(pack, "ui/fixtures/document/document-blood-types-copier.json"),
  "utf8",
));
const copierState = at(copierFixture, ["view", "documents", "3", "state", "data"]);
const routedDocumentId = "doc/2/1";
const routedDocument = { id: 2, generation: 1, title: "Document" };
const findNode = (nodes, id) => {
  for (const node of nodes) {
    if (node.id === id) return node;
    const nested = findNode(node.children ?? [], id);
    if (nested) return nested;
  }
  return undefined;
};
function checkRoute(body, state, suffix, source, calls, scope = "route:main") {
  const id = `${routedDocumentId}/${suffix}`;
  const expected = writing.writingPreview(id, state[source]);
  writing.resetWritingCounters();
  writing.resetTokenizeCalls();
  const result = body(routedDocumentId, routedDocument, structuredClone(state), true, scope);
  assert.deepEqual(findNode(result, id)?.children, expected, `${scope} keeps the full ${suffix} preview`);
  assert.equal(writing.tokenizeCalls(), calls, `${scope} tokenizes ${suffix} ${calls} times`);
  assert.equal(writing.writingCounters().markdownTextCalls, calls);
  if (!calls) assert.equal(writing.writingCounters().utf8LengthCalls, 0);
}

const checkFax = (calls, scope) => checkRoute(writing.faxBody, faxState, "loaded", "loadedpaper", calls, scope);
checkFax(1);
writing.finishPaperPreviews();
checkFax(0);
checkRoute(writing.copierBody, copierState, "original", "original", 1);
writing.finishPaperPreviews();
checkFax(0);
checkFax(1, "route:remote:1");
checkFax(0);
writing.finishPaperPreviews();
writing.finishPaperPreviews();
checkFax(1);
faxState.loadedpaper[0].text += " Updated without a revision bump.";
checkFax(1);

const documentsSource = await readFile(path.join(pack, "ui/documents.ts"), "utf8");
assert.match(documentsSource, /faxBody\(id, doc, selected\.value, active, scope\.scopeKey\)/,
  "the production fax route passes its HUD scope into the preview cache");
assert.match(documentsSource, /copierBody\(id, doc, selected\.value, active, scope\.scopeKey\)/,
  "the production copier route passes its HUD scope into the preview cache");

sheet[0].text += " Changed without a revision bump.";
projectSheet("main", 1);
sheet[0].style = { color: "#713b94", weight: 500 };
projectSheet("main", 1);
sheet[0].style.weight = 700;
projectSheet("main", 1);
projectSheet("main", 0);
projectSheet("remote:1:a", 1);
projectSheet("remote:1:b", 1);
writing.finishPaperPreviews();
writing.sweepHudCaches({ scopeKey: "remote:1:b" });
projectSheet("remote:1:b", 0);
projectSheet("remote:1:a", 1);
projectSheet("main", 0);
writing.finishPaperPreviews();
writing.finishPaperPreviews();
projectSheet("main", 1);
const overlong = [{ text: "z".repeat(writing.BODY_LIMIT + 1) }];
projectSheet("main", 1, overlong);
projectSheet("main", 1, overlong);
const clippedEmoji = [{ text: "🧪".repeat(writing.BODY_LIMIT / 2) }];
projectSheet("main", 1, clippedEmoji);
projectSheet("main", 1, clippedEmoji);
const exactEmoji = [{ text: "🧪".repeat(writing.BODY_LIMIT / 4) }];
projectSheet("main", 1, exactEmoji);
projectSheet("main", 0, exactEmoji);

const appendedFixture = JSON.parse(await readFile(
  path.join(pack, "ui/fixtures/document/document-blood-types-appended.json"),
  "utf8",
));
const mixedFragments = at(
  appendedFixture,
  ["view", "documents", "1", "state", "data", "committed"],
);
const table = structuredClone(mixedFragments);
projectSheet("remote:7:a", table.length, table, 1);
writing.finishPaperPreviews();
projectSheet("remote:7:a", 0, table);
table[0].text = alternateSource;
projectSheet("remote:7:a", table.length, table, 1);
projectSheet("remote:8:a", table.length, table, 1);
projectSheet("remote:8:a", 0, table);
const mixedId = "test/mixed";
const mixedClasses = ["paper-line", "paper-committed"];
const mixedProjection = writing.testTableProjection(`${mixedId}/markup/0`, parsed);
assert.ok(mixedProjection, "the accepted table produces its normal UI projection");
const mixedExpected = [writing.testStack(
  `${mixedId}/markup`,
  [
    ...mixedProjection,
    ...writing.testMarkdownText(`${mixedId}/fragment/1`, [mixedFragments[1]], mixedClasses).nodes,
  ],
  { dir: "column", cls: ["writing-markup-flow"] },
)];
writing.resetWritingCounters();
const mixedPreview = writing.writingPreview(mixedId, mixedFragments);
const mixedCounters = writing.writingCounters();
assert.deepEqual(mixedPreview, mixedExpected, "recognized markup and following prose keep their complete production tree");
assert.equal(mixedCounters.markdownTextCalls, mixedFragments.length, "mixed content builds one fallback per fragment");

assert.equal(
  writing.writingMarkupNodes("test/spill", [mixedFragments[0]], mixedClasses, 1),
  undefined,
  "an over-budget table projection spills to the established Markdown path",
);
const invalidFragments = [null, [], {}, { text: 42 }, { text: "kept" }];
assert.deepEqual(writing.fragmentList(invalidFragments), [{ text: "kept" }], "invalid fragments stay omitted");
const invalidPreview = writing.writingPreview("test/invalid", invalidFragments);
assert.equal(invalidPreview[0]?.id, "test/invalid/part/0");
assert.equal(invalidPreview.length, 1, "preview only contains admitted fragments");
assert.equal(writing.writingPreview("test/empty", [null, { text: "" }]), undefined);

const unicodeFragments = [{ text: `${"x".repeat(8191)}🧪` }, { text: "outside-budget" }];
assert.deepEqual(
  writing.fragmentList(unicodeFragments),
  [{ text: "x".repeat(8191) }],
  "UTF-8 clipping keeps the exact complete-scalar prefix within the body budget",
);
const unicodePreview = writing.writingPreview("test/unicode", unicodeFragments);
assert.equal(
  unicodePreview.filter((node) => node.id.startsWith("test/unicode/part/")).map((node) => node.text).join(""),
  "x".repeat(8191),
);
assert.equal(unicodePreview.length, 2, "the bounded fragment fits two nodes");
for (const line of ["aé☂🧪end", "🧪".repeat(21), "A".repeat(200), ""]) {
  for (const limit of [0, 1, 2, 3, 4, 5, 7, 8, 9, 10, 63, 64, 65]) {
    let prefix = "";
    for (const scalar of line) {
      if (Buffer.byteLength(prefix + scalar) > limit) break;
      prefix += scalar;
    }
    assert.equal(writing.sliceUtf8(line, limit), prefix);
  }
}
