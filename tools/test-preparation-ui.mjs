import assert from "node:assert/strict";
import { resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { test } from "node:test";

const engine = process.argv[2] ?? process.env.LUNATIC_ENGINE;
if (!engine) throw Error("Pass the engine checkout path.");
const { build } = await import(pathToFileURL(resolve(engine, "pack-ui/node_modules/esbuild/lib/main.js")));
const result = await build({
  stdin: {
    contents: [
      "export { default as ui } from './main';",
      "export { draftOnView, resetDraftSync } from './lobby-character';",
    ].join("\n"),
    resolveDir: fileURLToPath(new URL("../ui", import.meta.url)),
    loader: "ts",
  },
  alias: { "@lunatic/ui": resolve(engine, "pack-ui/sdk/index.ts") },
  bundle: true,
  format: "esm",
  platform: "node",
  write: false,
});
const { ui, draftOnView, resetDraftSync } = await import(
  `data:text/javascript;base64,${Buffer.from(result.outputFiles[0].text).toString("base64")}`,
);

const crewDoc = {
  "9": {
    id: 9,
    generation: 1,
    title: "",
    state: {
      document: "script",
      status: 2,
      data: {
        kind: "crew",
        fallback: "assistant",
        playing: false,
        generated_name: false,
        reply: 0,
        roles: [
          { id: "assistant", name: "Assistant", taken: 0, cap: 3 },
          { id: "engineer", name: "Engineer", taken: 0, cap: 2 },
        ],
      },
      actions: [],
    },
  },
};

const clientWith = (lines) => ({
  lines,
  time: { rate: 1 },
  connection: { delayed: false },
  hold: { frozen: false, control_held: false },
  presentation: { assets: null, drawing: { stalled: false, device_lost: false } },
});

function lobbyView({
  round = 102,
  revision = 0,
  draft = { name: "", choices: {} },
  recordValue = { version: 2, draft: { name: "Ada", choices: { fallback: true, ranked: ["engineer"] } } },
  recordFault = null,
  recordPersistent = true,
  client,
} = {}) {
  return {
    version: 5,
    revision: 1,
    body: false,
    state: {
      round: {
        round,
        phase: "preparing",
        remaining_seconds: 120,
        ready: 0,
        connected: 2,
        paused: false,
        waiting: true,
        fault: null,
      },
      preparation: {
        round,
        revision,
        draft,
        ready: false,
        can_edit: true,
        can_ready: true,
        issue: null,
      },
      packageRecord: {
        value: recordValue,
        persistent: recordPersistent,
        fault: recordFault,
      },
      ...(client ? { client } : {}),
    },
    log: [],
    documents: crewDoc,
  };
}

function findUiNode(node, id) {
  if (!node) return null;
  if (node.id === id) return node;
  for (const child of node.children ?? []) {
    const found = findUiNode(child, id);
    if (found) return found;
  }
  return null;
}

function freshDraftView() {
  return lobbyView({ draft: { name: "", choices: {} }, recordValue: null });
}

function dispatchUiEvent(view, id, type, value) {
  const control = findUiNode(ui.render(view), id);
  assert.ok(control, `rendered UI contains ${id}`);
  assert.equal(typeof ui.onEvent, "function");
  const event = { id: control.id, type };
  if (value !== undefined) event.value = value;
  return ui.onEvent(event, view);
}

function dispatchChange(view, id, value) {
  return dispatchUiEvent(view, id, "change", value);
}

test("exhausting restore SEND_CAP while held rearms once delivery resumes", () => {
  resetDraftSync();
  const heldView = lobbyView({ client: clientWith([]) });
  for (let i = 0; i < 64; i++) {
    const cmd = draftOnView(heldView);
    assert.equal(cmd?.kind, "character_draft", `restore send ${i + 1}`);
  }
  assert.equal(draftOnView(heldView), undefined, "caps sends while held without spamming");
  assert.equal(!!findUiNode(ui.render(heldView), "preparation/add")?.disabled, false, "dropped restore unlocks edits");

  // Once the trusted modal releases, a new actions_resumed seq rearms restore.
  const resumedView = lobbyView({
    client: clientWith([{
      seq: 1,
      kind: "notice",
      key: "engine.client.pack.actions_resumed",
      text: "Interface actions resumed.",
      repeats: 1,
    }]),
  });
  const retried = ui.onView(resumedView).action;
  assert.equal(retried?.kind, "character_draft");
  assert.equal(retried?.draft?.name, "Ada");
  assert.deepEqual(retried?.draft?.choices, { fallback: true, ranked: ["engineer"] });

  // Keeping the same seq still bounds retries and never loops forever.
  for (let i = 1; i < 64; i++) {
    assert.equal(draftOnView(resumedView)?.kind, "character_draft");
  }
  assert.equal(draftOnView(resumedView), undefined, "same seq does not loop unboundedly");

  // A subsequent action_not_sent release with a higher seq rearms again.
  const refusedRelease = lobbyView({
    client: clientWith([{
      seq: 2,
      kind: "refused",
      key: "engine.client.pack.action_not_sent",
      text: "Action was not sent.",
      repeats: 1,
    }]),
  });
  assert.equal(draftOnView(refusedRelease)?.kind, "character_draft");
});

test("exhausting write SEND_CAP while held rearms on delivery resume or record update", () => {
  resetDraftSync();
  const accepted = { name: "Di", choices: { fallback: true, ranked: [] } };
  const heldWrite = lobbyView({
    revision: 4,
    draft: accepted,
    recordFault: "invalid",
    client: clientWith([]),
  });
  for (let i = 0; i < 64; i++) {
    const cmd = draftOnView(heldWrite);
    assert.equal(cmd?.kind, "package_record_write", `write send ${i + 1}`);
  }
  assert.equal(draftOnView(heldWrite), undefined, "caps held writes without spamming");

  const resumedWrite = lobbyView({
    revision: 4,
    draft: accepted,
    recordFault: "invalid",
    client: clientWith([{
      seq: 5,
      kind: "notice",
      key: "engine.client.pack.actions_resumed",
      text: "Interface actions resumed.",
      repeats: 1,
    }]),
  });
  const retried = ui.onView(resumedWrite).action;
  assert.deepEqual(retried, {
    kind: "package_record_write",
    value: { version: 2, draft: accepted },
  });

  // Exhaust again at seq 5, then verify a record-state change also rearms writes.
  for (let i = 1; i < 64; i++) {
    assert.equal(draftOnView(resumedWrite)?.kind, "package_record_write");
  }
  assert.equal(draftOnView(resumedWrite), undefined);
  const clearedFault = lobbyView({
    revision: 4,
    draft: accepted,
    recordFault: null,
    client: clientWith([{
      seq: 5,
      kind: "notice",
      key: "engine.client.pack.actions_resumed",
      text: "Interface actions resumed.",
      repeats: 1,
    }]),
  });
  assert.equal(draftOnView(clearedFault)?.kind, "package_record_write");
});

test("whoever lost their body is not told to wait for the crew manifest", () => {
  const waits = (vitals) => {
    const view = lobbyView();
    view.state.round.phase = "playing";
    view.state.identity = { you: null, name: "" };
    view.documents = {};
    Object.assign(view.state, vitals);
    return JSON.stringify(ui.render(view)).includes('"lobby-waiting"');
  };
  assert.equal(waits({}), true, "no body yet");
  assert.equal(waits({ vitals: { values: [{ slot: 0, value: 0 }] } }), false, "readings outlive the body");
});

test("blank rank choices stay local through reorder and remove until name commit", () => {
  resetDraftSync();
  const view = freshDraftView();
  assert.equal(dispatchChange(view, "preparation/add", "assistant")?.action, undefined);
  assert.equal(draftOnView(view), undefined, "unsaved role does not reach the package record");
  let tree = ui.render(view);
  assert.equal(findUiNode(tree, "preparation/ranked/assistant/number")?.text, "1");
  assert.match(findUiNode(tree, "preparation/name-empty")?.text ?? "", /name|save/i);
  assert.equal(findUiNode(tree, "preparation/ready")?.disabled, true);
  assert.equal(dispatchChange(view, "preparation/add", "engineer")?.action, undefined);
  assert.equal(dispatchUiEvent(view, "preparation/ranked/engineer/up", "activate")?.action, undefined);
  tree = ui.render(view);
  assert.equal(findUiNode(tree, "preparation/ranked/engineer/number")?.text, "1");
  assert.equal(findUiNode(tree, "preparation/ranked/assistant/number")?.text, "2");
  assert.equal(dispatchUiEvent(view, "preparation/ranked/engineer/remove", "activate")?.action, undefined);
  tree = ui.render(view);
  assert.equal(findUiNode(tree, "preparation/ranked/assistant/number")?.text, "1");
  assert.deepEqual(dispatchChange(view, "preparation/name", "Ada")?.action?.draft, {
    name: "Ada",
    choices: { fallback: false, ranked: ["assistant"] },
  });
});

test("blank explicit fallback commits without a ranked role", () => {
  resetDraftSync();
  const view = freshDraftView();
  assert.equal(dispatchChange(view, "preparation/fallback", "assistant")?.action, undefined);
  const tree = ui.render(view);
  assert.equal(findUiNode(tree, "preparation/fallback")?.value, "assistant");
  assert.equal(findUiNode(tree, "preparation/ranked/assistant"), null);
  assert.deepEqual(dispatchChange(view, "preparation/name", "Bea")?.action?.draft, {
    name: "Bea",
    choices: { fallback: true, ranked: [] },
  });
});

test("a saved draft must reach the lobby before an unnamed choice can follow it", () => {
  resetDraftSync();
  const view = lobbyView();
  const restore = draftOnView(view);
  assert.equal(restore?.kind, "character_draft");
  const pending = {
    ...view,
    state: { ...view.state, preparationPending: true, preparationCanQueue: true },
  };
  for (const waiting of [view, pending]) {
    if (waiting === pending) assert.equal(draftOnView(pending), undefined);
    assert.equal(!!findUiNode(ui.render(waiting), "preparation/name")?.disabled, waiting === pending);
    for (const field of ["add", "fallback"]) {
      const id = `preparation/${field}`;
      assert.equal(findUiNode(ui.render(waiting), id)?.disabled, true, "hold unnamed edits during restore");
      assert.equal(dispatchChange(waiting, id, "assistant")?.action, undefined);
    }
    const tree = ui.render(waiting);
    assert.equal(findUiNode(tree, "preparation/ranked/assistant"), null);
    assert.equal(findUiNode(tree, "preparation/fallback")?.value, "__lobby__");
  }
  const accepted = lobbyView({ revision: 1, draft: restore.draft });
  assert.equal(draftOnView(accepted), undefined);
  assert.deepEqual(dispatchChange(accepted, "preparation/add", "assistant")?.action?.draft, {
    name: "Ada",
    choices: { fallback: true, ranked: ["engineer", "assistant"] },
  });
});

test("an arriving saved record does not displace a choice already made locally", () => {
  resetDraftSync();
  dispatchChange(freshDraftView(), "preparation/add", "assistant");
  const view = lobbyView();
  assert.equal(draftOnView(view), undefined, "a local edit takes precedence over auto-restore");
  assert.deepEqual(dispatchChange(view, "preparation/name", "Alex")?.action?.draft, {
    name: "Alex",
    choices: { fallback: false, ranked: ["assistant"] },
  });
});

test("queued Add after name blur keeps the complete local draft", () => {
  resetDraftSync();
  const view = freshDraftView();
  assert.equal(dispatchChange(view, "preparation/add", "assistant")?.action, undefined);
  assert.deepEqual(dispatchChange(view, "preparation/name", "Alex")?.action?.draft, {
    name: "Alex",
    choices: { fallback: false, ranked: ["assistant"] },
  });
  const pending = {
    ...view,
    state: { ...view.state, preparationPending: true, preparationCanQueue: true },
  };
  assert.deepEqual(dispatchChange(pending, "preparation/add", "engineer")?.action?.draft, {
    name: "Alex",
    choices: { fallback: false, ranked: ["assistant", "engineer"] },
  });
});

test("Add from the name field's own view queues even before a pending update", () => {
  resetDraftSync();
  const view = freshDraftView();
  const name = " " + "A".repeat(64) + " ";
  assert.equal(dispatchChange(view, "preparation/name", name)?.action?.kind, "character_draft");
  assert.deepEqual(dispatchChange(view, "preparation/add", "engineer")?.action?.draft, {
    name,
    choices: { fallback: false, ranked: ["engineer"] },
  });
  assert.equal(draftOnView(view), undefined, "an unconfirmed name never reaches the record");
});

test("reset, round changes, and authoritative drafts clear unnamed choices", () => {
  resetDraftSync();
  const view = freshDraftView();
  assert.equal(dispatchChange(view, "preparation/add", "assistant")?.action, undefined);
  resetDraftSync();
  assert.equal(findUiNode(ui.render(view), "preparation/ranked/assistant"), null);

  assert.equal(dispatchChange(view, "preparation/add", "assistant")?.action, undefined);
  const nextRound = lobbyView({ round: 103, draft: { name: "", choices: {} }, recordValue: null });
  assert.equal(findUiNode(ui.render(nextRound), "preparation/ranked/assistant"), null);
  assert.equal(dispatchChange(nextRound, "preparation/add", "assistant")?.action, undefined);
  const authoritative = lobbyView({
    round: 103,
    revision: 1,
    draft: { name: "Mira", choices: { fallback: false, ranked: ["engineer"] } },
    recordValue: null,
  });
  const tree = ui.render(authoritative);
  assert.equal(findUiNode(tree, "preparation/ranked/assistant"), null);
  assert.equal(findUiNode(tree, "preparation/ranked/engineer/name")?.text, "Engineer");
});
