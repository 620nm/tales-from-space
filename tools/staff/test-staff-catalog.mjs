import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { test } from "node:test";
import "../node/sdk-preamble.mjs";

const engine = process.argv[2] ?? process.env.LUNATIC_ENGINE;
if (!engine) throw Error("Pass the engine checkout path.");
const { build } = await import(pathToFileURL(resolve(engine, "pack-ui/node_modules/esbuild/lib/main.js")));
const output = await build({
  stdin: {
    contents: [
      "export { readStaff } from './staff/model';",
      "export { begin, event } from './view';",
      "export { spawnDrawer } from './staff/live/spawn';",
      "export { catalogRequest, MAX_CATALOG_ROWS, syncCatalog } from './staff/live/catalog';",
      "export { liveState, MAX_SPAWN_PROPERTY_DRAFTS, rememberSpawnPropertyDraft } from './staff/live/state';",
      "export { nullablePropertyOptions, propertyDraftValue, propertyOptionChoices, propertyOptionDraft, propertyOptionToken } from './staff/shared/property-values';",
    ].join("\n"),
    resolveDir: fileURLToPath(new URL("../../ui", import.meta.url)),
    loader: "ts",
  },
  alias: { "@lunatic/ui": resolve(engine, "pack-ui/sdk/index.ts") },
  bundle: true,
  format: "esm",
  platform: "node",
  write: false,
});
const {
  readStaff,
  begin,
  event,
  spawnDrawer,
  catalogRequest,
  MAX_CATALOG_ROWS,
  syncCatalog,
  liveState,
  MAX_SPAWN_PROPERTY_DRAFTS,
  rememberSpawnPropertyDraft,
  nullablePropertyOptions,
  propertyDraftValue,
  propertyOptionChoices,
  propertyOptionDraft,
  propertyOptionToken,
} = await import(
  `data:text/javascript;base64,${Buffer.from(output.outputFiles[0].text).toString("base64")}`,
);

const fixture = JSON.parse(await readFile(new URL("../../ui/staff/fixtures/staff-live.json", import.meta.url)));

const catalogItem = (prototype, name = prototype) => ({
  kind: "item",
  prototype,
  name,
  default_properties: { name },
  properties: [{ path: "name", label: "Name", type: "text", value: name, editable: true }],
});

test("staff-option codec preserves primitive identities, nullable Unset, and rejects absent choices", () => {
  const mixed = [1, "1", true, "true"];
  assert.deepEqual(
    propertyOptionChoices(mixed).map((choice) => choice.value),
    ["staff-option:1", 'staff-option:"1"', "staff-option:true", 'staff-option:"true"'],
  );
  assert.equal(propertyOptionDraft(1, mixed), "staff-option:1");
  assert.equal(propertyOptionDraft("1", mixed), 'staff-option:"1"');
  assert.strictEqual(propertyDraftValue("enum", "staff-option:1", mixed), 1);
  assert.strictEqual(propertyDraftValue("enum", 'staff-option:"1"', mixed), "1");
  assert.strictEqual(propertyDraftValue("enum", 'staff-option:"missing"', mixed), undefined);
  assert.strictEqual(propertyDraftValue("enum", "arbitrary", undefined), undefined);

  const nullable = nullablePropertyOptions(true, ["north", "south"]);
  assert(nullable);
  assert.deepEqual(propertyOptionChoices(nullable)[0], { value: "staff-option:null", text: "Unset" });
  assert.strictEqual(propertyDraftValue("enum", "staff-option:null", nullable), null);
  assert.strictEqual(propertyDraftValue("enum", "staff-option:null", ["north", "south"]), undefined);
  assert.equal(nullablePropertyOptions(true, undefined), undefined);
  assert.equal(propertyOptionToken({ value: 2, label: "Three" }), "staff-option:2");
});

test("spawn property drafts use bounded LRU and catalog paging caps aggregate rows", () => {
  const view = structuredClone(fixture.view);
  view.state.staff.payload.records.response = null;
  const session = readStaff(view);
  assert(session);
  const state = liveState(session);

  for (let index = 0; index <= MAX_SPAWN_PROPERTY_DRAFTS; index += 1) {
    const key = `item:draft-${index}`;
    rememberSpawnPropertyDraft(state, key, JSON.stringify({ name: `Draft ${index}` }), key);
  }
  assert.equal(Object.keys(state.spawnPropertyDrafts).length, MAX_SPAWN_PROPERTY_DRAFTS);
  assert.equal(state.spawnPropertyDrafts["item:draft-0"], undefined);
  assert.equal(state.spawnPropertyDrafts[`item:draft-${MAX_SPAWN_PROPERTY_DRAFTS}`], JSON.stringify({ name: `Draft ${MAX_SPAWN_PROPERTY_DRAFTS}` }));

  let action = catalogRequest(session, state, "item", "bounded", null);
  for (let page = 0; page < 24; page += 1) {
    const query = JSON.parse(action.request.action.Query.query);
    view.state.staff.payload.records.response = {
      request_id: action.request.request_id,
      query: { ...query, limit: 63 },
      refs: [],
      result: { kind: "catalog", items: [catalogItem("wrong-limit")], next: "wrong-next" },
    };
    syncCatalog(readStaff(view), state);
    assert.equal(state.catalog.pending, true, "mismatched query limit must not resolve pending catalog page");

    view.state.staff.payload.records.response = {
      request_id: action.request.request_id,
      query,
      refs: [],
      result: {
        kind: "catalog",
        items: Array.from({ length: 64 }, (_, row) => catalogItem(`bounded-${page}-${row}`)),
        next: `bounded-${page + 1}`,
      },
    };
    syncCatalog(readStaff(view), state);
    if (page < 23) action = catalogRequest(readStaff(view), state, "item", "bounded", state.catalog.next);
  }
  assert.equal(state.catalog.items.length, MAX_CATALOG_ROWS);
  assert.equal(state.catalog.next, null, "catalog paging stops at the aggregate row bound");

  const projected = [];
  for (const row of state.catalog.items) {
    const properties = row.properties;
    Object.defineProperty(row, "properties", {
      enumerable: true,
      get() { projected.push(row.prototype); return properties; },
    });
  }
  state.spawnKind = "item";
  state.spawnPrototype = "";
  const first = state.catalog.items[0].prototype;
  const last = state.catalog.items.at(-1).prototype;
  begin();
  spawnDrawer(session, null);
  assert.equal(state.spawnPrototype, first);
  assert.equal(projected.length, 1, "only the active catalog row needs properties");
  event({ id: "staff/live/spawn/prototype", value: last });
  assert.equal(state.spawnPrototype, last);
  assert.deepEqual(projected, [first, last]);
  begin();
  spawnDrawer(session, null);
  const placed = event({ id: "staff/live/spawn/place" });
  const spawn = placed.action.request.action.Edit.edit.Spawn;
  assert.equal(spawn.prototype, last);
  assert.deepEqual(JSON.parse(spawn.properties), { name: last });
  assert.deepEqual(projected, [first, last, last, last], "redraw and Place recheck the active row");
});

console.log("staff catalog: option codec, bounded drafts, row projection, and catalog paging");
