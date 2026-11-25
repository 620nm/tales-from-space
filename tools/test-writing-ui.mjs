import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const pack = fileURLToPath(new URL("..", import.meta.url));
const engine = resolve(process.argv[2] || process.env.LUNATIC_ENGINE || resolve(pack, "../lunatic"));
const { build } = await import(pathToFileURL(resolve(engine, "web/node_modules/esbuild/lib/main.js")));
const result = await build({
  stdin: { contents: "export { default as ui } from './main';", resolveDir: resolve(pack, "ui"), loader: "tsx" },
  alias: { "@lunatic/ui": resolve(engine, "web/sdk/index.ts") },
  bundle: true, format: "esm", platform: "node", write: false,
});
globalThis.__lunaticLocale = { tag: "en", catalog: JSON.parse(await readFile(resolve(pack, "locale/en.json"), "utf8")) };
const { ui } = await import(`data:text/javascript;base64,${Buffer.from(result.outputFiles[0].text).toString("base64")}`);
const flatten = (node) => [node, ...(node.children ?? []).flatMap(flatten)];
const fixture = async (name) => JSON.parse(await readFile(resolve(pack, `ui/fixtures/${name}.json`))).view;
const tree = (name) => flatten(ui.render(name));

const paper = tree(await fixture("document/document-paper"));
const committed = paper.filter((node) => node.id.startsWith("doc/1/1/paper/committed/part/"));
assert.equal(committed[1].style.color, "#bb2222");
assert.equal(committed.map(node => node.text).join(""), "Meet at the airlock. Bring the red key.");
assert(committed.every(node => node.markdown === true));
assert.equal(paper.find((node) => node.id === "doc/1/1/paper/draft").type, "textarea");
const sheet = paper.find((node) => node.id === "doc/1/1/paper/committed");
const field = sheet.children.at(-1);
assert.equal(field.flow, true);
assert.equal(field.submitOnly, true);
assert.equal(field.id, "doc/1/1/paper/draft");
const denseView = await fixture("document/document-paper");
const dense = "**x**".repeat(700);
denseView.documents["1"].state.data.draft = dense;
assert.equal(tree(denseView).find((node) => node.id === "doc/1/1/paper/draft").value, dense.slice(0, 4096));
const unicodeView = await fixture("document/document-paper");
const unicode = "😀".repeat(1024);
unicodeView.documents["1"].state.data.draft = unicode;
assert.equal(new TextEncoder().encode(tree(unicodeView).find((node) => node.id === "doc/1/1/paper/draft").value).length, 4096);
const splitView = await fixture("document/document-paper");
splitView.documents["1"].state.data.committed = [
  { text: "**left", style: { color: "#111111", weight: 400 } },
  { text: "right**", style: { color: "#222222", weight: 400 } },
];
const parts = view => tree(view).filter(node => node.id.startsWith("doc/1/1/paper/committed/part/"));
const splitParts = parts(splitView);
assert.deepEqual(splitParts.map(node => node.text), ["**left", "right**"], "marks remain independent across immutable fragments");
assert.deepEqual(splitParts.map(node => node.style.color), ["#111111", "#222222"]);
const markdownView = await fixture("document/document-paper");
markdownView.documents["1"].state.data.committed = [{ text: "**marked** and *italic*", style: { color: "#333333" } }];
assert.equal(parts(markdownView)[0].text, "**marked** and *italic*");
assert.equal(parts(markdownView)[0].markdown, true);
const fullView = await fixture("document/document-paper");
const full = "z".repeat(8192);
fullView.documents["1"].state.data.committed = [{ text: full, style: { font_family: "patrick-hand", color: "#202c2d", weight: 400 } }];
assert.equal(parts(fullView).map(node => node.text).join(""), full);
assert(parts(fullView).every(node => node.style.color === "#202c2d" && node.text.length <= 4096));
const copierView = await fixture("document/document-copier");
const copier = tree(copierView);
assert.equal(copier.find((node) => node.id === "doc/3/1/count").value, "1");
assert.equal(copier.find((node) => node.id === "doc/3/1/mode").value, "bw");
const emptyFaxView = await fixture("document/document-fax-empty");
const emptyMessage = (view) => tree(view).find((node) => node.id === "doc/2/1/directory/empty").text;
const onlineEmpty = emptyMessage(emptyFaxView);
emptyFaxView.documents["2"].state.data.powered = false;
assert.notEqual(emptyMessage(emptyFaxView), onlineEmpty);
emptyFaxView.documents["2"].state.data.powered = true;
emptyFaxView.documents["2"].state.data.network = null;
assert.notEqual(emptyMessage(emptyFaxView), onlineEmpty);
const confirmingFax = tree(await fixture("document/document-fax-confirm"));
assert(confirmingFax.some((node) => node.id === "doc/2/1/confirm"));
assert(confirmingFax.some((node) => node.id === "doc/2/1/directory/entry/1/name" && node.text.includes("[aa:02]")));
console.log("Writing UI: paper, fax, and copier projections passed");
