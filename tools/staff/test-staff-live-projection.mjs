import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { test } from "node:test";
import "../node/sdk-preamble.mjs";

const engine = process.argv[2] ?? process.env.LUNATIC_ENGINE;
if (!engine) throw new Error("Pass the engine checkout path.");
const { build } = await import(pathToFileURL(resolve(engine, "pack-ui/node_modules/esbuild/lib/main.js")));
const output = await build({
  stdin: {
    contents: [
      "export { resetStaffLocal } from './staff/actions';",
      "export { readStaff } from './staff/model';",
      "export { liveOverlay, liveWorkspace, selectedEntity } from './staff/live';",
      "export { rememberReviewTarget } from './staff/live/review';",
      "export { liveState } from './staff/live/state';",
      "export { propertyDraftJson } from './staff/shared/property-values';",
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
  liveOverlay,
  liveWorkspace,
  liveState,
  readStaff,
  rememberReviewTarget,
  resetStaffLocal,
  selectedEntity,
  propertyDraftJson,
} = await import(
  `data:text/javascript;base64,${Buffer.from(output.outputFiles[0].text).toString("base64")}`,
);

const source = JSON.parse(await readFile(new URL("../../ui/staff/fixtures/staff-live.json", import.meta.url)));

function cloneView() {
  return structuredClone(source.view);
}

function countEntityFinds(session) {
  let finds = 0;
  const entities = session.entities;
  session.entities = new Proxy(entities, {
    get(target, property, receiver) {
      if (property === "find") {
        return (...args) => {
          finds += 1;
          return Array.prototype.find.call(target, ...args);
        };
      }
      return Reflect.get(target, property, receiver);
    },
  });
  return {
    get count() { return finds; },
    reset() { finds = 0; },
  };
}

test("empty live review skips a second selected entity projection", () => {
  const session = readStaff(cloneView());
  assert(session);
  resetStaffLocal();
  liveState(session).review = null;

  const finds = countEntityFinds(session);
  assert.equal(liveWorkspace(session).id, "staff/live/layout");
  assert.equal(finds.count, 2);
  assert.equal(liveOverlay(session), null);
  assert.equal(finds.count, 2);
});

test("pending live review stays scoped to its exact selected reference", () => {
  const session = readStaff(cloneView());
  assert(session);
  resetStaffLocal();
  const target = selectedEntity(session);
  assert(target);
  rememberReviewTarget(session, target);
  liveState(session).review = { verb: "delete", target: { ...target.ref } };

  const finds = countEntityFinds(session);
  assert.equal(liveOverlay(session)?.id, "staff/review/scrim");
  assert.equal(finds.count, 1);

  assert(session.entities[1]);
  assert(session.inspector);
  session.inspector.target = { ...session.entities[1].ref };
  finds.reset();
  assert.equal(liveOverlay(session), null);
  assert.equal(finds.count, 1);
});

test("native selected payload keeps identity, profile card and capability array", () => {
  const view = cloneView();
  const session = readStaff(view);
  assert(session);
  assert.equal(session.entities.length, 8);
  assert.equal(session.entities[0].ref.kind, "entity");
  assert.equal(session.entities[0].name, "Mara Venn");
  const nameless = cloneView();
  delete nameless.state.staff.payload.world.entities.at(-1).name;
  assert.equal(readStaff(nameless)?.entities.at(-1)?.name, "player · 4294967304");

  const entity = selectedEntity(session);
  assert(entity);
  assert.equal(entity.ref.kind, "body");
  assert.equal(entity.accountId, "dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd");
  assert.equal(entity.mindId, "4294967307");
  assert.equal(entity.profileCard?.username, "Mara Venn");
  assert.equal(entity.capabilities?.freeze, true);
  assert.equal(entity.capabilities?.duplicate, true);
  assert.equal(entity.capabilities?.property, true);
  assert.equal(entity.readOnly, false);
});

test("missing native property capability omits property permission on projected entity", () => {
  const view = cloneView();
  view.state.staff.payload.selected.payload.capabilities = [
    "inspect", "freeze", "drive", "delete", "move", "duplicate",
  ];
  const session = readStaff(view);
  assert(session);
  const entity = selectedEntity(session);
  assert(entity);
  assert.equal(entity.capabilities?.property, undefined);
});

test("property draft encoder refuses invalid numbers and removed enum choices", () => {
  assert.equal(propertyDraftJson("number", "not-a-number"), undefined);
  assert.equal(propertyDraftJson("number", "2.5"), "2.5");
  assert.equal(propertyDraftJson("string", "123"), '"123"');
  assert.equal(propertyDraftJson("enum", 'staff-option:"east"', ["south", "north"]), undefined);
  assert.equal(propertyDraftJson("enum", "staff-option:null", ["north"]), undefined);
  assert.equal(propertyDraftJson("enum", "staff-option:null", [{ value: null, label: "Unset" }, "north"]), "null");
});

test("world classification stays separate from its canonical entity reference", () => {
  const view = cloneView();
  view.state.staff.payload.selected.target = { round: "84", kind: "entity", id: "4294967297" };
  view.state.staff.payload.selected.payload.reference = view.state.staff.payload.selected.target;
  view.state.staff.payload.selected.payload.kind = "entity";
  const entity = selectedEntity(readStaff(view));
  assert(entity);
  assert.equal(entity.kind, "player");
  assert.equal(entity.ref.kind, "entity");
});

test("stale exact references cannot act on a current entity with the same id", () => {
  const view = cloneView();
  view.state.staff.round_id = "85";
  view.state.staff.payload.current_round = "85";
  view.state.staff.payload.world.entities[0].ref.round = "85";
  const session = readStaff(view);
  assert(session);
  const entity = selectedEntity(session);
  assert(entity);
  assert.equal(entity.id, "4294967297");
  assert.equal(entity.ref.round, "84");
  assert.equal(entity.readOnly, true);
});

for (const [name, change] of [
  ["tombstone", (view) => { view.state.staff.payload.selected.tombstone = true; }],
  ["nonlive", (view) => { view.state.staff.payload.selected.payload.live = false; }],
  ["opaque reference", (view) => {
    view.state.staff.payload.selected.target = { round: "84", kind: "virus", id: "spore-alpha" };
    view.state.staff.payload.selected.payload.reference = view.state.staff.payload.selected.target;
  }],
  ["account reference", (view) => {
    view.state.staff.payload.selected.target = { round: "", kind: "account", id: "dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" };
    view.state.staff.payload.selected.payload.reference = view.state.staff.payload.selected.target;
  }],
]) {
  test(`${name} selections mark the projected entity read-only`, () => {
    const view = cloneView();
    change(view);
    const session = readStaff(view);
    assert(session);
    assert.equal(selectedEntity(session)?.readOnly, true);
  });
}

console.log("staff live projection: native payload, exact identity and historical safety");
