import assert from "node:assert/strict";
import { test } from "node:test";
import { resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import "./node/sdk-preamble.mjs";

const engine = process.argv[2] ?? process.env.LUNATIC_ENGINE;
if (!engine) throw Error("Pass the engine checkout path.");
const { build } = await import(pathToFileURL(resolve(engine, "pack-ui/node_modules/esbuild/lib/main.js")));
const built = await build({
  stdin: {
    contents: `export { readoutText } from './labels';
      export { desktopPane } from './documents-desktop';
      export { default as hud, renderGameplayHud } from './main';
      export { workspaceRules } from './theme/workspace';
      export { begin, event } from './view';`,
    resolveDir: fileURLToPath(new URL("../ui", import.meta.url)),
    loader: "ts",
  },
  alias: { "@lunatic/ui": resolve(engine, "pack-ui/sdk/index.ts") },
  bundle: true,
  format: "esm",
  platform: "node",
  write: false,
});
const { readoutText, desktopPane, renderGameplayHud, workspaceRules, begin, event } = await import(
  `data:text/javascript;base64,${Buffer.from(built.outputFiles[0].text).toString("base64")}`,
);

function walkNodes(node, out = []) {
  if (!node || typeof node !== "object") return out;
  out.push(node);
  if (Array.isArray(node.children)) {
    for (const child of node.children) walkNodes(child, out);
  }
  return out;
}

test("readout text hides arbitrary JSON and resolves only explicit labels", () => {
  const cases = [
    ["missing", undefined, ""],
    ["object", { private: "object payload" }, ""],
    ["array", ["private array payload"], ""],
    ["number", 42, "42"],
    ["explicit label", { plain: "Explicit value" }, "Explicit value"],
  ];
  for (const [name, value, expected] of cases) {
    assert.equal(readoutText(value), expected, `${name} readout`);
  }
});

test("laptop desktop renders interactive remote viewport and full re-rendered HUD inside inner content", () => {
  const cameraKey = "android_AND-0001";
  const view = {
    body: true,
    state: {
      identity: { you: 1, name: "Operator" },
      remote: {
        active: true,
        camera: cameraKey,
        label: "android shell",
        body: true,
        state: {
          identity: { you: 1, name: "android shell" },
          inventory: {
            receipt: 1,
            active: 0,
            hands: [{ name: "wrench", sprite: "wrench" }, null],
            held: [null, null],
            equipment: [],
          },
          targets: {
            base: "target_doll",
            zones: [{ id: "chest", label: "chest", sprite: "target_chest", rect: [0.34, 0.31, 0.28, 0.28] }],
          },
          target: { zone: 0 },
          bodyStatus: {
            state: { controllable: true, animate: true, label: "Standing" },
            can_respawn: false,
          },
          throwing: false,
          inspections: [],
        },
        documents: {},
        log: [{ name: "android shell", text: "Systems online." }],
      },
    },
    documents: {},
    log: [],
  };
  const doc = { id: 1, generation: 1, title: "laptop", owner_sprite: "laptop_on" };
  const scriptState = {
    document: "script",
    status: 2,
    actions: [{ id: "close_app", max_bytes: 0 }, { id: "power", max_bytes: 0 }],
    data: {
      kind: "desktop",
      powered: true,
      apps: [],
      active_app: {
        app: "android",
        camera_key: cameraKey,
        target_id: "AND-0001",
        target_name: "android shell",
      },
    },
  };
  begin();
  const root = desktopPane("doc/1/1", doc, scriptState, true, undefined, view, renderGameplayHud);
  const all = walkNodes(root);
  const stage = all.find((n) => n.id === "doc/1/1/remote-stage");
  assert.ok(stage, "remote stage mounts inside laptop desktop pane");
  assert.ok(stage.class?.includes("remote-screen-stage"), "remote stage carries remote-screen-stage class");
  assert.ok(!stage.class?.includes("pane"), "remote stage does not inherit pane's 560px maxWidth clamp");
  const stageRule = workspaceRules.find((r) => r.class === "remote-screen-stage");
  assert.equal(stageRule?.props.maxWidth, "100%", "remote-screen-stage expands to full window width");
  assert.equal(stageRule?.props.minWidth, 0, "remote-screen-stage clears minWidth");
  assert.equal(stageRule?.props.padding, 0, "remote-screen-stage has zero padding");

  const viewport = all.find((n) => n.type === "viewport" && n.camera === cameraKey);
  assert.ok(viewport, "interactive viewport renders inside laptop desktop pane");
  assert.equal(viewport.interactive, true, "remote android viewport is marked interactive");

  const hudLayer = all.find((n) => n.id === "doc/1/1/remote-hud");
  assert.ok(hudLayer, "re-rendered HUD layer mounts inside laptop stage");
  assert.ok(!hudLayer.class?.includes("pane"), "remote HUD layer does not inherit pane constraints");
  const hudNodes = walkNodes(hudLayer);
  const hudIds = new Set(hudNodes.map((n) => n.id));
  assert.ok(hudIds.has(`remote/${cameraKey}/hud-comms`), "remote HUD includes chat/comms panel");
  assert.ok(hudIds.has(`remote/${cameraKey}/hud-controls`), "remote HUD includes hands/doll/actions controls");
  assert.ok(hudIds.has(`remote/${cameraKey}/hand/0/pick`), "remote HUD renders android hands");
  assert.ok(hudIds.has(`remote/${cameraKey}/doll`), "remote HUD renders android target doll");
  assert.ok(!hudIds.has(`remote/${cameraKey}/chat-channel`), "remote HUD omits OOC channel selector");
  assert.equal(hudNodes.length, hudIds.size, "remote HUD node IDs are unique");

  const useSelf = event({ type: "click", id: `remote/${cameraKey}/use_self` });
  assert.deepEqual(useSelf, {
    action: { kind: "remote", camera: cameraKey, action: { kind: "use_self" } },
  });
  const rest = event({ type: "click", id: `remote/${cameraKey}/rest` });
  assert.deepEqual(rest, {
    action: { kind: "remote", camera: cameraKey, action: { kind: "set_resting", on: true } },
  });
  const aim = event({ type: "click", id: `remote/${cameraKey}/zone/chest` });
  assert.deepEqual(aim, {
    action: { kind: "remote", camera: cameraKey, action: { kind: "zone", zone: "chest" } },
  });
});
