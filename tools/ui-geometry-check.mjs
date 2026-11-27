import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { test } from "node:test";
import { assertInventoryStorageGeometry } from "./node/inventory-geometry.mjs";

const root = process.argv[2];
assert.ok(root, "pass the ui-shots output directory");

const cases = [
  { file: "preparation.rects.json", contact: "preparation-contact", width: 1280, height: 800 },
  { file: "preparation-contact.rects.json", contact: "contact/window", width: 1280, height: 800 },
  { file: "preparation-compact.rects.json", contact: "preparation-contact", width: 1024, height: 640 },
  { file: "preparation-contact-compact.rects.json", contact: "contact/window", width: 1024, height: 640 },
];
const intersects = (a, b) =>
  a.x < b.x + b.w && a.x + a.w > b.x && a.y < b.y + b.h && a.y + a.h > b.y;
const readJson = (path) => JSON.parse(readFileSync(join(root, path), "utf8"));
const requiredBox = (boxes, id) => {
  const box = boxes[id];
  assert.ok(box, `${id} has a rendered rectangle`);
  assert.ok(box.w > 0 && box.h > 0, `${id} has visible area`);
  return box;
};

for (const { file, contact, width, height } of cases) {
  test(`${file}: contact leaves OOC visible at ${width}x${height}`, () => {
    const geometry = JSON.parse(readFileSync(join(root, "preparation", file), "utf8"));
    assert.equal(geometry.viewport.w, width);
    assert.equal(geometry.viewport.h, height);
    const boxes = [
      ["contact", geometry.boxes[`lunatic/tfs/${contact}`]],
      ["footer", geometry.boxes["lunatic/tfs/chat-pane/footer"]],
      ["entry", geometry.boxes["lunatic/tfs/chat"]],
    ];
    for (const [name, box] of boxes) {
      assert.ok(box, `${name} has a rectangle`);
      assert.ok(box.x >= 0 && box.y >= 0, `${name} starts inside the viewport`);
      assert.ok(box.x + box.w <= width && box.y + box.h <= height,
        `${name} ends inside the viewport`);
    }
    const [, contactBox] = boxes[0];
    const [, footer] = boxes[1];
    const [, entry] = boxes[2];
    assert.ok(!intersects(contactBox, footer), "contact does not intersect the chat footer");
    assert.ok(!intersects(contactBox, entry), "contact does not intersect the chat entry");
  });
}

test("the desktop keeps 16:9 content with and without the media pane", () => {
  for (const fixture of ["laptop-files", "laptop-desktop"]) {
    const { boxes } = readJson(`laptop/${fixture}.rects.json`);
    const content = requiredBox(boxes, "lunatic/tfs/doc/1/1#body");
    assert.ok(Math.abs(content.w / content.h - 16 / 9) < 0.01, `${fixture} content stays 16:9`);
    const host = requiredBox(boxes, "lunatic/tfs/doc/1/1/drive/host");
    const editor = requiredBox(boxes, "lunatic/tfs/doc/1/1/editor");
    assert.ok(!intersects(host, editor), `${fixture} host and editor occupy separate panes`);
    if (fixture === "laptop-files") {
      const media = requiredBox(boxes, "lunatic/tfs/doc/1/1/drive/media");
      assert.ok(!intersects(media, host) && !intersects(media, editor), "media occupies the third pane");
    }
  }
});

test("laptop file reader retains its crowded lines and truncation marker", () => {
  const text = readJson("laptop/laptop-files.lines.json").lines;
  const prefix = "lunatic/tfs/doc/1/1/reader/content/line/";
  const lineIds = Object.keys(text).filter((id) =>
    id.startsWith(prefix) && /^\d+$/.test(id.slice(prefix.length)) && text[id]?.length > 0);
  assert.ok(new Set(lineIds).size >= 32,
    `reader line output contains at least 32 distinct entries (found ${lineIds.length})`);

  const markerId = "lunatic/tfs/doc/1/1/reader/content/truncated";
  assert.ok(text[markerId]?.length > 0, "the truncation marker has measured text output");
});

const inventoryControls = ["hand/0/pick", "hand/1/pick", "hand-controls", "carry"];
for (const [name, path, root, nested, parent] of [
  ["worn", "inventory/inventory-worn-roster.rects.json", "storage/equipment/back/", "storage/equipment/back/0", "stored/equipment/back/0/take"],
  ["held", "storage/storage-nested.rects.json", "storage/hand/0/", "storage/hand/0/0", "stored/hand/0/0/take"],
]) {
  test(`${name} storage windows use their measured anchors`, () => {
    assertInventoryStorageGeometry(readJson(path), { root, nested, parent, controls: inventoryControls });
  });
}
