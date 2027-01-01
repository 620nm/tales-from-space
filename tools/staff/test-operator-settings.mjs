import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { resolve } from "node:path";
import { beforeEach, test } from "node:test";
import { fileURLToPath, pathToFileURL } from "node:url";
import "../node/sdk-preamble.mjs";

const engine = process.argv[2] ?? process.env.LUNATIC_ENGINE;
if (!engine) throw Error("Pass the engine checkout path.");
const { build } = await import(pathToFileURL(resolve(engine, "pack-ui/node_modules/esbuild/lib/main.js")));
const output = await build({
  stdin: {
    contents: [
      "export { default as ui } from './staff/main';",
      "export { settingsLabel } from './staff/settings';",
      "export { labels } from '@lunatic/pack-ui/staff-settings/labels';",
    ].join("\n"),
    resolveDir: fileURLToPath(new URL("../../ui", import.meta.url)),
    loader: "ts",
  },
  alias: {
    "@lunatic/ui": resolve(engine, "pack-ui/sdk/index.ts"),
    "@lunatic/pack-ui": resolve(engine, "pack-ui/sdk"),
  },
  bundle: true, format: "esm", platform: "node", write: false,
});
const { ui, settingsLabel, labels } = await import(
  `data:text/javascript;base64,${Buffer.from(output.outputFiles[0].text).toString("base64")}`,
);
const fixture = JSON.parse(await readFile(new URL("../../ui/staff/fixtures/operator-settings.json", import.meta.url)));
const page = fixture.steps.find((step) => step.type === "view").view.state.staff.payload.records.response;
const tab = "staff/workspace-nav/settings";
let view;
let tree;

function update() {
  const reply = ui.onView(view);
  tree = ui.render(view);
  return reply?.action;
}

function find(id, node = tree) {
  if (node.id === id) return node;
  for (const child of node.children ?? []) {
    const match = find(id, child);
    if (match) return match;
  }
}

function send(id, value) {
  const reply = ui.onEvent({ id, type: value === undefined ? "activate" : "change", value }, view);
  tree = ui.render(view);
  return reply?.action;
}

function open() {
  const { request } = send(find(tab).event);
  assert.deepEqual(request.action, { Settings: { offset: 0 } });
  return request.request_id;
}

function deliver(request_id) {
  view.state.staff.payload.records.response = { ...page, request_id };
  assert.equal(update(), undefined);
}

beforeEach(() => {
  ui.onView({ state: {} });
  view = structuredClone(fixture.view);
  assert.equal(update(), undefined);
});

test("every shared editor label resolves in the pack catalog", () => {
  for (const name of Object.keys(labels)) {
    const text = settingsLabel(name);
    assert.ok(text && !text.startsWith("lunatic/tfs:"), name);
  }
});

test("profile and cursor reads keep their reply slot until the exact answer arrives", () => {
  const profile = send("staff/header/operator/open").request;
  const records = view.state.staff.payload.records;
  const query = JSON.parse(profile.action.Query.query);
  assert.equal(query.op, "profile");
  assert.equal(find(tab).disabled, true);
  assert.equal(send(find(tab).event), undefined);
  records.response = { request_id: "foreign", query, result: null };
  assert.equal(update(), undefined);
  assert.equal(find(tab).disabled, true);
  records.response = { request_id: profile.request_id, query, result: null, error: "staff.forbidden" };
  assert.equal(update(), undefined);
  assert.ok(!find(tab).disabled);

  records.response = { request_id: "old", query: { op: "cases", after: "12" }, error: "staff.cursor_not_issued" };
  const retry = update().request;
  assert.equal(find(tab).disabled, true);
  records.response = { request_id: retry.request_id, query: { op: "cases" }, result: { kind: "cases", items: [] } };
  assert.equal(update(), undefined);
  const read = open();
  assert.equal(send("staff/workspace/live"), undefined);
  assert.equal(send("staff/header/operator/open"), undefined);
  assert.ok(find("settings/cancel-read"));
  assert.equal(find("staff/live/layout"), undefined);
  records.response = { request_id: "late", query: { op: "cases", after: "2" }, error: "staff.cursor_not_issued" };
  assert.equal(update(), undefined, "a cursor recovery cannot displace the pending settings read");
  assert.equal(find("settings/value"), undefined);
  deliver(read);
  assert.equal(find("settings/value").value, "60");
});

test("stop waiting frees a displaced read without retrying or accepting a late reply", () => {
  const profile = send("staff/header/operator/open").request;
  const records = view.state.staff.payload.records;
  const query = JSON.parse(profile.action.Query.query);
  const stop = `staff/navigation/stop-wait/${profile.request_id}`;
  assert.equal(find(stop), undefined);
  records.response = { request_id: "canvas-inspect", query, result: null };
  assert.equal(update(), undefined);
  assert.equal(find(tab).disabled, true);
  assert.equal(send(find(stop).event), undefined);
  assert.equal(find(stop), undefined);
  assert.ok(!find(tab).disabled);
  const read = open();
  records.response = { request_id: profile.request_id, query, result: null };
  assert.equal(update(), undefined);
  assert.equal(send(stop), undefined);
  assert.ok(find("settings/cancel-read"));
  deliver(read);
  assert.equal(find("settings/value").value, "60");
});

test("hidden drafts survive navigation, ignore hidden presses and expire with their authority", () => {
  deliver(open());
  send("settings/value", "72");
  send("staff/workspace/cases");
  assert.equal(find("settings/content"), undefined);
  assert.equal(send("settings/refresh"), undefined);
  send("settings/value", "1");
  assert.equal(send(find(tab).event), undefined);
  assert.equal(find("settings/value").value, "72");
  send("settings/apply");
  assert.ok(find("settings/confirm"));
  send("staff/workspace/live");
  view.state.staff.payload.settings_available = false;
  assert.equal(update(), undefined);
  assert.equal(find(tab), undefined);
  view.state.staff.payload.settings_available = true;
  assert.equal(update(), undefined);
  const read = open();
  assert.equal(find("settings/confirm"), undefined);
  assert.equal(send("settings/confirm"), undefined);
  deliver(read);
  assert.equal(find("settings/value").value, "60");
});

test("operator replacement and round change retire old reads even with the grant intact", () => {
  const staff = view.state.staff;
  for (const change of [{ operator: { ...staff.operator, id: "b".repeat(64) } }, { round_id: "85" }]) {
    const prior = open();
    Object.assign(staff, change);
    assert.equal(update(), undefined);
    assert.equal(find("settings/content"), undefined);
    const fresh = open();
    assert.notEqual(fresh, prior);
    deliver(prior);
    assert.ok(find("settings/cancel-read"));
    assert.equal(find("settings/value"), undefined);
    send("settings/cancel-read");
    staff.active = false;
    update();
    assert.equal(find(tab), undefined);
    staff.active = true;
    update();
  }
});
