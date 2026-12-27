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
  test(`${file}: setup and OOC clear the trusted controls at ${width}x${height}`, () => {
    const geometry = JSON.parse(readFileSync(join(root, "preparation", file), "utf8"));
    assert.equal(geometry.viewport.w, width);
    assert.equal(geometry.viewport.h, height);
    // The trusted Settings button sits 4 px from the top and is 28 px tall.
    for (const id of ["lobby-ooc-column", "lobby-setup", "lobby/setup/title"]) {
      const box = requiredBox(geometry.boxes, `lunatic/tfs/${id}`);
      assert.ok(box.y >= 36, `${id} leaves 4 px below Settings`);
    }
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

test("hud-target-doll.rects.json: target doll wraps long labels and aligns anatomical limbs", () => {
  const geometry = JSON.parse(
    readFileSync(join(root, "hud", "hud-target-doll.rects.json"), "utf8"),
  );
  assert.equal(geometry.viewport.w, 1366);
  assert.equal(geometry.viewport.h, 768);
  const doll = geometry.boxes["lunatic/tfs/doll"];
  const block = geometry.boxes["lunatic/tfs/doll-block"];
  const label = geometry.boxes["lunatic/tfs/doll-label"];
  for (const [name, box] of [["doll", doll], ["doll-block", block], ["doll-label", label]]) {
    assert.ok(box, `${name} has a rectangle`);
    assert.ok(box.x >= 0 && box.y >= 0, `${name} starts inside the viewport`);
    assert.ok(
      box.x + box.w <= geometry.viewport.w && box.y + box.h <= geometry.viewport.h,
      `${name} ends inside the viewport`,
    );
  }
  assert.equal(doll.w, 64, "doll figure is 64px wide");
  assert.ok(label.w <= doll.w, `doll-label width ${label.w} exceeds ${doll.w}px doll figure`);
  assert.ok(block.w <= doll.w, `doll-block width ${block.w} exceeds ${doll.w}px doll figure`);
  assert.ok(
    label.x >= doll.x && label.x + label.w <= doll.x + doll.w,
    "doll-label stays horizontally within the doll figure",
  );

  const labelLines = readJson("hud/hud-target-doll.lines.json").lines["lunatic/tfs/doll-label"];
  assert.ok(
    Array.isArray(labelLines) && labelLines.length >= 2,
    `long doll-label should wrap instead of eliding (got ${labelLines?.length ?? 0} line(s))`,
  );
  for (const line of labelLines) {
    assert.ok(line.w <= doll.w, `doll-label line width ${line.w} exceeds ${doll.w}px figure`);
    assert.ok(line.slack >= 0, `doll-label line overflows its box (slack ${line.slack})`);
  }

  const leftArm = requiredBox(geometry.boxes, "lunatic/tfs/zone/left_arm");
  const rightArm = requiredBox(geometry.boxes, "lunatic/tfs/zone/right_arm");
  const leftLeg = requiredBox(geometry.boxes, "lunatic/tfs/zone/left_leg");
  const rightLeg = requiredBox(geometry.boxes, "lunatic/tfs/zone/right_leg");
  const dollMidX = doll.x + doll.w / 2;
  assert.ok(leftArm.x + leftArm.w / 2 > dollMidX, "left_arm sits on viewer-right (figure L)");
  assert.ok(rightArm.x + rightArm.w / 2 < dollMidX, "right_arm sits on viewer-left (figure R)");
  assert.ok(leftLeg.x + leftLeg.w / 2 > dollMidX, "left_leg sits on viewer-right (figure L)");
  assert.ok(rightLeg.x + rightLeg.w / 2 < dollMidX, "right_leg sits on viewer-left (figure R)");
  assert.ok(leftArm.x > rightArm.x && leftLeg.x > rightLeg.x, "left limbs sit right of right limbs");
});

test("the desktop keeps 16:9 content with and without the media pane", () => {
  for (const fixture of ["laptop-files", "laptop-desktop"]) {
    const { boxes } = readJson(`laptop/${fixture}.rects.json`);
    const content = requiredBox(boxes, "lunatic/tfs/doc/modules#body");
    assert.ok(Math.abs(content.w / content.h - 16 / 9) < 0.01, `${fixture} content stays 16:9`);
    const host = requiredBox(boxes, "lunatic/tfs/doc/modules/drive/host");
    const editor = requiredBox(boxes, "lunatic/tfs/doc/modules/editor");
    assert.ok(!intersects(host, editor), `${fixture} host and editor occupy separate panes`);
    if (fixture === "laptop-files") {
      const media = requiredBox(boxes, "lunatic/tfs/doc/modules/drive/media");
      assert.ok(!intersects(media, host) && !intersects(media, editor), "media occupies the third pane");
    }
  }
});

test("laptop file reader retains its crowded lines and truncation marker", () => {
  const text = readJson("laptop/laptop-files.lines.json").lines;
  const prefix = "lunatic/tfs/doc/modules/reader/content/line/";
  const lineIds = Object.keys(text).filter((id) =>
    id.startsWith(prefix) && /^\d+$/.test(id.slice(prefix.length)) && text[id]?.length > 0);
  assert.ok(new Set(lineIds).size >= 32,
    `reader line output contains at least 32 distinct entries (found ${lineIds.length})`);

  const markerId = "lunatic/tfs/doc/modules/reader/content/truncated";
  assert.ok(text[markerId]?.length > 0, "the truncation marker has measured text output");
});

test("document-unavailable emits no text lines for private object or array readouts", () => {
  const lines = readJson("document/document-unavailable.lines.json").lines;
  assert.ok(lines["lunatic/tfs/doc/modules/part/0/stats/3/label"]?.length > 0,
    "object readout label has measured text output");
  assert.ok(lines["lunatic/tfs/doc/modules/part/0/readouts/0/label"]?.length > 0,
    "array readout label has measured text output");
  assert.equal(lines["lunatic/tfs/doc/modules/part/0/stats/3/value"], undefined,
    "private object readout produces no measured text line");
  assert.equal(lines["lunatic/tfs/doc/modules/part/0/readouts/0/value"], undefined,
    "private array readout produces no measured text line");
});

test("hover cards preserve declared row and priority ordering", () => {
  const actions = readJson("hover/hover-actions.rects.json").boxes;
  const ordered = ["face", "self", "examine", "range", "suggestion"]
    .map((name) => requiredBox(actions, `lunatic/tfs-overlay/hover/hint/${name}`));
  for (let i = 1; i < ordered.length; i++) {
    assert.ok(ordered[i - 1].y < ordered[i].y, `hover action row ${i - 1} sits above row ${i}`);
  }
  const custom = readJson("hover/hover-other-and-construction.rects.json").boxes;
  const wire = requiredBox(custom, "lunatic/tfs-overlay/hover/hint/wire_frame");
  const view = requiredBox(custom, "lunatic/tfs-overlay/hover/hint/view_interface");
  assert.ok(wire.y < view.y, "lower order hover row sits above higher order row");
});

test("speech-stack.rects.json: bubbles stack upward per speaker without overprinting and collapse on expiry", () => {
  const geometry = readJson("hover/speech-stack.rects.json");
  assert.equal(geometry.viewport.w, 800);
  assert.equal(geometry.viewport.h, 500);
  const { boxes } = geometry;
  const expired = boxes["lunatic/tfs/speech/1/6"];
  assert.ok(!expired || (expired.w === 0 && expired.h === 0), "expired bubble collapses to zero area");

  const stack1 = requiredBox(boxes, "lunatic/tfs/speech/1");
  const b7 = requiredBox(boxes, "lunatic/tfs/speech/1/7");
  const b9 = requiredBox(boxes, "lunatic/tfs/speech/1/9");
  const b11 = requiredBox(boxes, "lunatic/tfs/speech/1/11");
  const stack2 = requiredBox(boxes, "lunatic/tfs/speech/2");
  const b8 = requiredBox(boxes, "lunatic/tfs/speech/2/8");
  const b10 = requiredBox(boxes, "lunatic/tfs/speech/2/10");
  const comms = requiredBox(boxes, "lunatic/tfs/hud-comms");

  for (const [name, box] of [
    ["speech/1", stack1], ["speech/2", stack2],
    ["speech/1/7", b7], ["speech/1/9", b9], ["speech/1/11", b11],
    ["speech/2/8", b8], ["speech/2/10", b10],
  ]) {
    assert.ok(box.x >= 0 && box.y >= 0, `${name} starts inside viewport`);
    assert.ok(box.x + box.w <= 800 && box.y + box.h <= 500, `${name} ends inside viewport`);
    assert.ok(!intersects(box, comms), `${name} stays clear of hud-comms`);
  }

  assert.ok(Math.abs(stack1.y - b7.y) < 0.5, "expired bubble leaves no gap above speaker 1 oldest active bubble");
  assert.ok(b7.y + b7.h < b9.y, "speaker 1 oldest bubble sits strictly above wrapped middle bubble");
  assert.ok(b9.y + b9.h < b11.y, "speaker 1 wrapped bubble sits strictly above newest bubble");
  assert.ok(b9.h > b11.h, "wrapped middle bubble is taller than single-line newest bubble");
  assert.ok(Math.abs((b11.y + b11.h) - 240) < 0.5, "speaker 1 newest bubble sits on its bottom anchor");
  assert.ok(Math.abs((stack1.y + stack1.h) - 240) < 0.5, "speaker 1 stack bottom sits on its anchor");

  assert.ok(b8.y + b8.h < b10.y, "speaker 2 older bubble sits strictly above newest bubble");
  assert.ok(Math.abs((b10.y + b10.h) - 240) < 0.5, "speaker 2 newest bubble sits on its bottom anchor");
  assert.ok(Math.abs((stack2.y + stack2.h) - 240) < 0.5, "speaker 2 stack bottom sits on its anchor");
  assert.ok(!intersects(stack1, stack2), "separate speakers do not overlap");
  assert.ok(stack1.x + stack1.w < stack2.x, "speaker 1 and speaker 2 stay horizontally separated");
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

const lobbyCases = [
  { path: "preparation/preparation-playing.rects.json", panelId: "lobby", width: 1024, height: 768 },
  { path: "preparation/preparation-playing-invalid.rects.json", panelId: "lobby", width: 1024, height: 768 },
  { path: "preparation/preparation-name-ack-playing.rects.json", panelId: "lobby", width: 1024, height: 768 },
  { path: "preparation/preparation-ending.rects.json", panelId: "lobby", width: 1024, height: 768 },
  { path: "lobby/lobby-refused.rects.json", panelId: "lobby", width: 1024, height: 768 },
  { path: "lobby/lobby-empty.rects.json", panelId: "lobby", width: 1024, height: 768 },
  { path: "lobby/lobby-waiting.rects.json", panelId: "lobby-waiting", width: 1024, height: 768 },
  { path: "lobby/lobby.rects.json", panelId: "lobby", width: 1600, height: 1000 },
];

for (const { path, panelId, width, height } of lobbyCases) {
  test(`${path}: ${panelId} stays clear of chat and HUD comms at ${width}x${height}`, () => {
    const geometry = readJson(path);
    assert.equal(geometry.viewport.w, width);
    assert.equal(geometry.viewport.h, height);
    const card = requiredBox(geometry.boxes, `lunatic/tfs/${panelId}`);
    const chat = requiredBox(geometry.boxes, "lunatic/tfs/chat-pane");
    const comms = requiredBox(geometry.boxes, "lunatic/tfs/hud-comms");
    for (const [name, box] of [[panelId, card], ["chat-pane", chat], ["hud-comms", comms]]) {
      assert.ok(box.x >= 0 && box.y >= 0, `${name} starts inside the viewport`);
      assert.ok(box.x + box.w <= width && box.y + box.h <= height, `${name} ends inside the viewport`);
    }
    assert.ok(!intersects(card, chat), `${panelId} does not overlap chat-pane`);
    assert.ok(!intersects(card, comms), `${panelId} does not overlap hud-comms`);
  });
}
