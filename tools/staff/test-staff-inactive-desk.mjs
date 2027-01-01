import assert from "node:assert/strict";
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
      "export { default as ui } from './staff/main';",
      "export { readStaff } from './staff/model';",
      "export { selectedEntity } from './staff/live';",
      "export { staffRequest } from './staff/shared/actions';",
    ].join("\n"),
    resolveDir: fileURLToPath(new URL("../../ui", import.meta.url)),
    loader: "ts",
  },
  alias: {
    "@lunatic/ui": resolve(engine, "pack-ui/sdk/index.ts"),
    "@lunatic/pack-ui/staff-settings": resolve(engine, "pack-ui/sdk/staff-settings.ts"),
  },
  bundle: true,
  format: "esm",
  platform: "node",
  write: false,
});
const { ui, readStaff, selectedEntity, staffRequest } = await import(
  `data:text/javascript;base64,${Buffer.from(output.outputFiles[0].text).toString("base64")}`,
);

function nodes(node) {
  return [node, ...(node?.children ?? []).flatMap(nodes)];
}

function findNode(tree, id) {
  return nodes(tree).find((item) => item.id === id) ?? null;
}

function inactiveDeskView(extraPayload = {}) {
  return {
    version: 5,
    revision: 7,
    body: false,
    state: {
      staff: {
        allowed: true,
        active: false,
        revision: "7",
        round_id: "84",
        frozen: false,
        control_held: false,
        operator: {
          id: "a".repeat(64),
          username: "Sol",
          avatar: "portrait-01",
          role: "owner",
        },
        payload: {
          current_round: "84",
          revision: "7",
          records: {
            cases: [
              {
                reference: { round: "84", kind: "case", id: "1201" },
                created_at: 1230,
                label: "Docking audit",
                direct_anchor_history: [{ round: "", kind: "account", id: "b".repeat(64) }],
                case_addressed_events: [],
                attachments: [],
                notes: [],
                statuses: [],
                outcomes: [],
              },
            ],
            response: null,
          },
          ...extraPayload,
        },
      },
    },
    documents: {},
    log: [],
  };
}

test("inactive desk forces durable cases workspace and omits live controls", () => {
  const view = inactiveDeskView({ settings_available: true });
  const tree = ui.render(view);

  assert.equal(findNode(tree, "staff/workspace-nav/live"), null);
  assert.equal(findNode(tree, "staff/workspace-nav/settings"), null);
  assert.equal(findNode(tree, "staff/header/exit"), null);
  // The desk is opaque so the HUD's lobby beneath never reads through.
  assert(tree.class.includes("staff-shell-desk"));
  assert.notEqual(findNode(tree, "staff/workspace-nav/cases"), null);
  assert.notEqual(findNode(tree, "staff/workspace-nav/economy"), null);
  assert.notEqual(findNode(tree, "staff/cases/layout"), null);
  assert.equal(findNode(tree, "staff/live/layout"), null);
  assert.notEqual(findNode(tree, "staff/cases/select/1201"), null);

  // Switching to economy workspace stays durable and keeps live tab absent.
  const navEconomy = ui.onEvent({ id: "staff/workspace/economy", type: "activate" }, view);
  assert.equal(navEconomy.action, undefined);
  const economyTree = ui.render(view);
  assert.equal(findNode(economyTree, "staff/workspace-nav/live"), null);
  assert.notEqual(findNode(economyTree, "staff/economy/layout"), null);

  // Switching back to cases restores the durable case workspace.
  const navCases = ui.onEvent({ id: "staff/workspace/cases", type: "activate" }, view);
  assert.equal(navCases.action, undefined);
  const casesTree = ui.render(view);
  assert.notEqual(findNode(casesTree, "staff/cases/layout"), null);
});

test("staff package never encodes Enter and marks inactive selections read-only", () => {
  const view = inactiveDeskView({
    selected: {
      target: { round: "84", kind: "body", id: "4294967300" },
      found: true,
      tombstone: false,
      payload: {
        live: true,
        name: "Mara Venn",
        capabilities: ["inspect", "freeze"],
      },
    },
  });
  const session = readStaff(view);
  assert(session);
  assert.equal(session.allowed, true);
  assert.equal(session.active, false);

  const entity = selectedEntity(session);
  assert(entity);
  assert.equal(entity.readOnly, true);

  const enterAttempt = staffRequest(session, { kind: "enter" });
  assert.deepEqual(enterAttempt.request.action, {});
});
