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

test("exhausting restore SEND_CAP while held rearms once delivery resumes", () => {
  resetDraftSync();
  const heldView = lobbyView({ client: clientWith([]) });
  for (let i = 0; i < 64; i++) {
    const cmd = draftOnView(heldView);
    assert.equal(cmd?.kind, "character_draft", `restore send ${i + 1}`);
  }
  assert.equal(draftOnView(heldView), undefined, "caps sends while held without spamming");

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
