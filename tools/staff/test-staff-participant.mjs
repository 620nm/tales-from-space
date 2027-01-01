import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { resolve } from "node:path";
import { test } from "node:test";
import { fileURLToPath, pathToFileURL } from "node:url";
import "../node/sdk-preamble.mjs";

const engine = process.argv[2] ?? process.env.LUNATIC_ENGINE;
if (!engine) throw Error("Pass the engine checkout path.");
const { build } = await import(pathToFileURL(resolve(engine, "pack-ui/node_modules/esbuild/lib/main.js")));
const output = await build({
  stdin: {
    contents: [
      "export { default as ui } from './staff/main';",
      "export { resetStaffLocal } from './staff/actions';",
      "export { MAX_CASE_NESTED_ROWS, resetRecordCaches } from './staff/cases/records';",
      "export { LIMITS, validateTree } from '@engine-contract';",
    ].join("\n"),
    resolveDir: fileURLToPath(new URL("../../ui", import.meta.url)), loader: "ts",
  },
  alias: {
    "@engine-contract": resolve(engine, "pack-ui/contract/contract.ts"),
    "@lunatic/ui": resolve(engine, "pack-ui/sdk/index.ts"),
    "@lunatic/pack-ui/staff-settings": resolve(engine, "pack-ui/sdk/staff-settings.ts"),
  },
  bundle: true, format: "esm", platform: "node", write: false,
});
const { ui, resetStaffLocal, resetRecordCaches, MAX_CASE_NESTED_ROWS, LIMITS, validateTree } = await import(
  `data:text/javascript;base64,${Buffer.from(output.outputFiles[0].text).toString("base64")}`,
);
const fixture = JSON.parse(await readFile(new URL("../../ui/staff/fixtures/participant-actions.json", import.meta.url)));
const root = "staff/cases/participant/";
const profile = "b".repeat(64);
const original = `${profile}/9007199254740995`;
const reference = { round: "83", kind: "case", id: "1201" };
const playerText = "Please check in.";
const event = { round: "84", kind: "event", id: "9007199254740997" };

function desk(change = () => {}) {
  ui.onView({ ...fixture.view, state: {} });
  resetStaffLocal();
  resetRecordCaches();
  const view = structuredClone(fixture.view);
  const staff = view.state.staff;
  const payload = staff.payload;
  change(payload, staff);
  const nodes = (node) => [node, ...(node.children ?? []).flatMap(nodes)];
  const draw = () => new Map(nodes(validateTree(ui.render(view))).map((node) => [node.id, node]));
  let tree;
  const update = () => {
    const action = ui.onView(view)?.action;
    tree = draw();
    return action;
  };
  const send = (name, value, raw = view) => {
    const id = name.startsWith("staff/") ? name : root + name;
    const action = ui.onEvent({ id, type: value === undefined ? "activate" : "change", value }, raw)?.action;
    tree = draw();
    return action;
  };
  const node = (name) => tree.get(name.startsWith("staff/") ? name : root + name);
  assert.equal(update(), undefined);
  return { view, staff, payload, send, update, node };
}

function receipt(request, result = { kind: "participant", case: reference, profile, event }) {
  return { request_id: request.request_id, query: structuredClone(request.action), result, refs: [], cursor: null, error: null };
}

test("only a live controller can choose an exact session and start a case without a Mind", () => {
  for (const change of [
    (payload) => { delete payload.participant_control; },
    (payload) => { payload.participant_control = "true"; },
    (_, staff) => { staff.active = false; },
    (_, staff) => { staff.allowed = false; },
    (_, staff) => { staff.operator = null; },
  ]) {
    const { node, send } = desk(change);
    assert.equal(node("target"), undefined);
    assert.equal(send("confirm"), undefined);
  }
  const { node, send } = desk((payload) => {
    payload.records = { cases: [], response: null };
    payload.profiles[0].session = 7;
  });
  send("target", `${profile}/7`);
  assert.equal(node("create"), undefined);
  send("target", original);
  assert.equal(node("remove"), undefined);
  assert.deepEqual(JSON.parse(send("create").request.action.Records.request), {
    op: "create_case", anchor: { round: "", kind: "account", id: profile },
  });
});

test("stale case creation releases participant controls and settings without replaying the mutation", () => {
  const { staff, payload, send, update, node } = desk((payload) => {
    payload.settings_available = true;
    payload.records = { cases: [], response: null };
  });
  send("target", original);
  const { request } = send("create");
  assert.ok(node("loading"));
  assert.equal(send("staff/workspace/settings"), undefined);
  staff.revision = "8";
  assert.equal(update(), undefined);
  assert.ok(node("loading"), "a revision change alone does not settle a request");
  staff.payload = { error: "staff.stale_revision", participant_control: true, settings_available: true };
  assert.equal(update(), undefined);
  assert.equal(node("loading"), undefined);
  staff.payload = payload;
  payload.records.response = receipt(request, { kind: "case_created", case: reference });
  assert.equal(update(), undefined, "a late receipt cannot reopen the retired case");
  send("target", original);
  assert.ok(node("create"));
  assert.deepEqual(send("staff/workspace/settings").request.action, { Settings: { offset: 0 } });
});

test("retiring a displaced read also releases the case it superseded", () => {
  const { payload, send, update, node } = desk((payload) => {
    payload.settings_available = true;
    payload.records.response = null;
  });
  send("target", original);
  const create = send("create").request;
  const latest = send("staff/cases/rail/first").request;
  const stop = `staff/navigation/stop-wait/${latest.request_id}`;
  payload.records.response = { request_id: "inspect", query: { op: "profile" }, result: null };
  assert.equal(update(), undefined);
  assert.ok(node("loading"));
  assert.equal(send(stop), undefined);
  assert.equal(node(stop), undefined);
  assert.ok(node("target"));
  payload.records.response = receipt(create, { kind: "case_created", case: reference });
  assert.equal(update(), undefined, "the old receipt cannot open a different case");
  assert.deepEqual(send("staff/workspace/settings").request.action, { Settings: { offset: 0 } });
});

test("one published directory reply releases superseded case waits without replaying writes", () => {
  for (const mode of ["directory", "case", "context", "create"]) {
    const { payload, send, update, node } = desk((payload) => {
      payload.settings_available = true;
      payload.records.response = null;
    });
    const { records } = payload;
    const first = "staff/cases/rail/first";
    const read = (request, result) => ({ ...receipt(request, result), query: JSON.parse(request.action.Query.query) });
    let earlier;
    if (mode === "create") {
      send("target", original);
      earlier = send("create").request;
      assert.equal(JSON.parse(earlier.action.Records.request).op, "create_case");
    } else {
      earlier = send(mode === "directory" ? first : "staff/cases/select/1201").request;
      if (mode === "context") {
        records.response = read(earlier, { kind: "case", case: records.cases[0] });
        earlier = update().request;
        assert.equal(JSON.parse(earlier.action.Query.query).op, "context");
      }
    }
    const latest = send(first).request;
    assert.notEqual(earlier.request_id, latest.request_id);
    assert.equal(update(), undefined);
    assert.ok(node("loading"));
    assert.equal(send("staff/workspace/settings"), undefined);
    records.response = read(latest, { kind: "cases", items: records.cases });
    assert.equal(update(), undefined, mode);
    assert.ok(node("target"), mode);
    if (mode === "create") {
      records.response = receipt(earlier, { kind: "case_created", case: reference });
      assert.equal(update(), undefined, "a displaced create cannot trigger a late open");
    }
    if (mode === "case") {
      assert.deepEqual(JSON.parse(send("open").request.action.Query.query), { op: "case", case: reference, limit: 64 });
    } else {
      assert.deepEqual(send("staff/workspace/settings").request.action, { Settings: { offset: 0 } });
    }
  }
});

test("creating A then opening B keeps B through either receipt order", () => {
  for (const createdFirst of [true, false]) {
    const { payload, staff, send, update, node } = desk();
    const { records } = payload;
    send("target", original);
    const create = send("create").request;
    const created = { ...reference, round: "84", id: "1202" };
    staff.revision = "8";
    records.cases.unshift({ ...records.cases[0], reference: created, label: "A" });
    assert.equal(update(), undefined, "the updated view can precede the write receipt");
    const open = send("staff/cases/select/1201").request;
    const showCreate = () => {
      records.response = receipt(create, { kind: "case_created", case: created });
      assert.equal(update(), undefined, "A cannot issue another query over B");
      assert.match(node("staff/cases/timeline/title").text, /^1201 /);
    };
    if (createdFirst) showCreate();
    const selected = records.cases[1];
    records.response = {
      ...receipt(open, { kind: "case", case: selected }), query: JSON.parse(open.action.Query.query),
    };
    const context = update().request;
    const query = JSON.parse(context.action.Query.query);
    assert.equal(query.op, "context");
    assert.deepEqual(query.anchor, selected.direct_anchor_history[0]);
    if (!createdFirst) showCreate();
    records.response = { ...receipt(context, { kind: "context", context: { anchor: query.anchor }, rows: [] }), query };
    assert.equal(update(), undefined);
    showCreate();
    assert.ok(node("target"), "both waits retire without replaying the write");
  }
});

test("an intervening workspace or profile selection supersedes create navigation", () => {
  for (const id of ["staff/workspace/live", "staff/header/operator/open"]) {
    const { payload, send, update, node } = desk();
    send("target", original);
    const create = send("create").request;
    const follow = send(id);
    if (id.endsWith("/open")) assert.equal(JSON.parse(follow.request.action.Query.query).op, "profile");
    payload.records.response = receipt(create, { kind: "case_created", case: { ...reference, id: "1202" } });
    assert.equal(update(), undefined);
    if (!follow) assert.equal(node("staff/cases/timeline/title"), undefined);
  }
});

test("only a new host refusal retires an unsent opening read", () => {
  const { send, update, view, node } = desk((payload) => { payload.records.response = null; });
  const line = { seq: 4, kind: "refused", key: "engine.client.pack.action_not_sent", text: "Not sent.", repeats: 1 };
  view.state.client = {
    lines: [line], time: { rate: 1 }, connection: { delayed: false }, hold: { frozen: false, control_held: false },
    presentation: { assets: null, drawing: { stalled: false, device_lost: false } },
  };
  assert.equal(update(), undefined);
  const { request } = send("open");
  assert.equal(update(), undefined);
  assert.ok(node("loading"));
  line.seq++;
  assert.equal(update(), undefined);
  assert.ok(node("target"));
  assert.notEqual(send("open").request.request_id, request.request_id);
  assert.equal(update(), undefined);
  assert.ok(node("loading"), "the refusal is consumed once");
});

test("case waits end with the operator, round or control grant", () => {
  for (const change of [
    (staff) => { staff.operator.id = "c".repeat(64); },
    (staff) => { staff.round_id = "85"; },
    (staff) => { staff.payload.participant_control = false; },
  ]) {
    const { send, staff, update, node } = desk();
    send("target", original);
    assert.ok(send("create").request.action.Records);
    change(staff);
    assert.equal(update(), undefined);
    staff.payload.participant_control = true;
    assert.equal(update(), undefined);
    assert.ok(node("target"));
    assert.equal(node("loading"), undefined);
  }
});

test("a case summary alone cannot authorize action and private notes never become public reasons", () => {
  const { send, node } = desk((payload) => { payload.records.response = null; });
  send("target", original);
  assert.ok(node("open"));
  assert.equal(node("reason"), undefined);
  assert.equal(send("confirm"), undefined);
  const current = desk();
  const field = "staff/cases/workflow/1201/note";
  current.send(field, "Private witness statement.");
  current.send("target", original);
  assert.equal(current.node("reason").value, "");
  current.send("reason", playerText);
  current.send("remove");
  assert.equal(current.node("profile").text, profile);
  assert.match(current.node("effect").text, /9007199254740995/);
  assert.equal(current.node("public").text.includes("Private"), false);
  current.send("cancel");
  assert.equal(current.send("confirm"), undefined);
  assert.deepEqual(JSON.parse(current.send(field + "/save").request.action.Records.request), {
    op: "note", case: reference, text: "Private witness statement.",
  });
});

test("private history pages preserve drafts, the exact session and off-page outcome recipients", () => {
  const accounts = [profile, ...Array.from({ length: 16 }, (_, index) =>
    profile.slice(0, 8) + index.toString(16).padStart(50, "0") + profile.slice(-6))];
  const workflow = "staff/cases/workflow/1201";
  const outcome = "staff/cases/outcome/1201";
  const { node, send, payload } = desk((payload) => {
    const item = payload.records.response.result.case;
    item.attachments = accounts.slice(1).map((id) => ({ round: "", kind: "account", id }));
    item.notes = Array.from({ length: 17 }, (_, i) => ({ text: `Note ${i}`.padEnd(250, ".") }));
    item.statuses = Array.from({ length: 18 }, (_, i) => ({ value: `Status ${i}`.padEnd(240, ".") }));
    item.outcomes = Array.from({ length: 19 }, (_, i) => ({ value: `Outcome ${i}`.padEnd(230, ".") }));
  });
  send("target", original);
  send("reason", playerText);
  send(`${workflow}/note`, "Private draft");
  send(`${outcome}/value`, "Reviewed");
  const first = "staff/cases/recipient/1201/0";
  const last = "staff/cases/recipient/1201/16";
  const caption = node(first).text;
  assert.equal(node(first).label, accounts[0]);
  send(first);
  send("staff/cases/recipients/1201/page/next");
  assert.equal(node(last).text, caption, "the compact display ids collide");
  assert.equal(node(last).label, accounts[16]);
  send(last);
  for (const key of ["notes", "statuses", "outcomes"]) {
    const rows = payload.records.response.result.case[key];
    const id = `${workflow}/${key}`;
    assert.equal(node(`${id}/page/range`).text, `1–16 of ${rows.length}`);
    for (const [index, row] of rows.entries()) {
      if (index === 16) assert.equal(send(`${id}/page/next`), undefined);
      assert.equal(node(`${id}/${index}`).text, row.text ?? row.value);
    }
    assert.equal(node(`${id}/0`), undefined);
  }
  assert.ok(node(`${workflow}/notes/16`));
  assert.ok(node(last));
  assert.equal(node(`${workflow}/note`).value, "Private draft");
  assert.equal(node("reason").value, playerText);
  send("remove");
  assert.equal(node("profile").text, profile);
  assert.match(node("effect").text, /9007199254740995/);
  send("cancel");
  assert.deepEqual(JSON.parse(send(`${outcome}/save`).request.action.Records.request), {
    op: "outcome", case: reference, value: "Reviewed", reason: "", label: "", recipients: accounts.slice(1, -1),
  });
});

test("a long Unicode entry stays whole across nodes and never displaces the lift control", () => {
  const workflow = "staff/cases/workflow/1201";
  const long = "x".repeat(LIMITS.text - 1) + "🪐" + "z".repeat(LIMITS.text);
  const reason = "y".repeat(LIMITS.text + 1);
  const { node, send } = desk((payload) => {
    const item = payload.records.response.result.case;
    item.notes = Array.from({ length: MAX_CASE_NESTED_ROWS }, (_, i) => ({ text: i === 16 ? long : `Note ${i}` }));
    item.statuses = [{ value: long }, { value: "Open" }];
    item.outcomes = [{ value: long, reason, label: "Reviewed" }];
  });
  const read = (id) => {
    const parts = [node(id).text];
    while (node(`${id}/part/${parts.length}`)) parts.push(node(`${id}/part/${parts.length}`).text);
    for (const part of parts) assert.doesNotMatch(part, /[\ud800-\udfff]/u);
    return parts.join("");
  };
  assert.ok(node("staff/cases/timeline/case-limit"));
  assert.equal(read(`${workflow}/statuses/0`), long);
  assert.equal(read(`${workflow}/outcomes`), long);
  assert.equal(read(`${workflow}/outcomes/reason`), reason);
  assert.equal(node("staff/cases/outcome/1201/value").value, "");
  assert.equal(node("staff/cases/outcome/1201/save").disabled, true);
  send("target", original);
  const page = `${workflow}/notes/page`;
  send(`${page}/next`);
  assert.equal(node(`${page}/range`).text, `17–17 of ${MAX_CASE_NESTED_ROWS}`);
  assert.equal(read(`${workflow}/notes/16`), long);
  send(`${page}/last`);
  assert.equal(node(`${workflow}/notes/${MAX_CASE_NESTED_ROWS - 1}`).text, `Note ${MAX_CASE_NESTED_ROWS - 1}`);
  send(`${page}/first`);
  assert.equal(node(`${workflow}/notes/0`).text, "Note 0");
  send("lift");
  assert.deepEqual(send("confirm").request.action.Participant, { case: reference, profile, action: "Lift" });
});

test("an open confirmation cannot follow a replacement, operator change, revision or revocation", () => {
  for (const replace of [
    (staff) => { staff.payload.profiles[1].session = "9007199254740996"; },
    (staff) => { staff.payload.profiles[1].id = "c".repeat(64); },
    (staff) => { staff.payload.records.cases[0].reference.round = "84"; },
    (staff) => { staff.revision = "8"; },
    (staff) => { staff.operator.id = "c".repeat(64); },
    (staff) => { staff.payload.participant_control = false; },
    (staff) => { staff.round_id = "85"; },
  ]) {
    const { send, node, view, update } = desk();
    send("target", original);
    send("reason", playerText);
    send("remove");
    assert.ok(node("confirm"));
    replace(view.state.staff);
    assert.equal(send("confirm"), undefined, "recheck the actual input view before a repaint");
    update();
    assert.equal(node("confirm"), undefined);
  }
});

test("the public reason counts Unicode scalars and invalid minutes never request an indefinite refusal", () => {
  const { send, node } = desk();
  send("target", original);
  for (const reason of ["\u200e \u202e", "🪐".repeat(161)]) {
    send("reason", reason);
    assert.equal(node("refuse").disabled, true);
    send("remove");
    assert.equal(node("confirm"), undefined);
  }
  send("reason", "🪐".repeat(160));
  assert.ok(!node("remove").disabled);
  for (const minutes of ["", "0", "0.1", "-1", "1e6", "9007199254740992"]) {
    send("minutes", minutes);
    assert.equal(node("refuse").disabled, true);
    send("refuse");
    assert.equal(node("confirm"), undefined);
  }
});

test("disconnect matches the reviewed socket and only a matching receipt refreshes that case once", () => {
  const { send, node, payload, update } = desk();
  send("target", original);
  send("reason", playerText);
  send("remove");
  const { request } = send("confirm");
  assert.equal(request.round_id, "84");
  assert.equal(request.revision, "7");
  assert.deepEqual(request.action, {
    Participant: { case: reference, profile, action: { Disconnect: { session: "9007199254740995", reason: playerText } } },
  });
  assert.equal(send("confirm"), undefined);
  assert.equal(send("staff/workspace/live"), undefined);
  const records = payload.records;
  const reply = receipt(request);
  records.response = { ...reply, request_id: "earlier" };
  assert.equal(update(), undefined);
  records.response = receipt(request);
  records.response.query.Participant.action.Disconnect.session = "9007199254740993";
  assert.equal(update(), undefined);
  assert.ok(node("pending"));
  records.response = reply;
  assert.deepEqual(JSON.parse(update().request.action.Query.query), { op: "case", case: reference, limit: 64 });
  assert.match(node("result").text, /9007199254740997/);
  assert.equal(update(), undefined);
});

test("an offline case target supports timed and indefinite refusal and lift without a transport", () => {
  for (const [name, action] of [
    ["refuse", { Refuse: { reason: playerText, duration_ms: 5 * 60_000 } }],
    ["permanent", { Refuse: { reason: playerText } }],
    ["lift", "Lift"],
  ]) {
    const { send, node, payload, update } = desk((payload) => { payload.profiles = []; });
    send("target", `${profile}/`);
    assert.equal(node("remove"), undefined);
    if (name !== "lift") send("reason", playerText);
    send("minutes", "5");
    send(name);
    const { request } = send("confirm");
    assert.deepEqual(request.action, { Participant: { case: reference, profile, action } });
    const response = receipt(request);
    if (name === "permanent") response.query.Participant.action.Refuse.duration_ms = null;
    payload.records.response = response;
    assert.ok(update().request.action.Query);
    assert.ok(node("result").class.includes("staff-good"));
  }
});

test("uncertain, failed and lost results permit read-only recovery without claiming success", () => {
  for (const mode of ["wrong-event-round", "replaced", "pre-intent", "missing"]) {
    const { send, node, payload, update } = desk();
    send("target", original);
    send("reason", playerText);
    send("remove");
    const { request } = send("confirm");
    if (mode === "wrong-event-round") {
      payload.records.response = receipt(request, { kind: "participant", case: reference, profile, event: { ...event, round: "83" } });
    } else if (mode === "replaced") {
      payload.records.response = { ...receipt(request, null), error: "staff.stale_session" };
    } else if (mode === "pre-intent") {
      payload.error = "staff.stale_revision";
      payload.records.response = null;
    }
    const action = mode === "missing" ? send("check") : update();
    assert.deepEqual(JSON.parse(action.request.action.Query.query), { op: "case", case: reference, limit: 64 });
    assert.ok(node("result").class.includes("staff-warning"));
    if (mode === "replaced") assert.match(node("result").text, /connection has ended/);
    assert.equal(update(), undefined);
  }
});

test("an error-only active view recovers the case once and leaves all live controls hidden", () => {
  const { send, node, staff, update } = desk();
  send("target", original);
  send("reason", playerText);
  send("remove");
  assert.ok(send("confirm").request.action.Participant);
  staff.payload = { error: "staff.stale_session" };
  assert.deepEqual(JSON.parse(update().request.action.Query.query), { op: "case", case: reference, limit: 64 });
  assert.equal(node("target"), undefined);
  assert.equal(update(), undefined);
});

test("error-only recovery keeps halving oversized case replies when control returns", () => {
  const { send, node, payload, staff, update } = desk();
  const saved = structuredClone(payload);
  const fullCase = structuredClone(saved.records.response.result.case);
  send("target", original);
  send("reason", playerText);
  send("remove");
  assert.ok(send("confirm").request.action.Participant);
  staff.payload = { error: "staff.stale_session" };
  const recovery = update().request;
  const recoveryQuery = JSON.parse(recovery.action.Query.query);
  assert.deepEqual(recoveryQuery, { op: "case", case: reference, limit: 64 });
  staff.payload = saved;
  saved.records.response = {
    request_id: recovery.request_id,
    query: recoveryQuery,
    result: null,
    error: "staff.response_too_large",
  };
  const halved = update();
  assert.ok(halved, "oversized recovery reply must retry at a smaller limit");
  const halvedQuery = JSON.parse(halved.request.action.Query.query);
  assert.deepEqual(halvedQuery, { op: "case", case: reference, limit: 32 });
  saved.records.response = {
    ...receipt(halved.request, { kind: "case", case: fullCase, next: null }),
    query: halvedQuery,
  };
  assert.equal(update(), undefined);
  assert.ok(node("target"), "participant controls return once the halved recovery loads");
  assert.equal(node("open"), undefined, "the halved case reply actually populated the cache");
  assert.deepEqual(
    JSON.parse(send("staff/cases/timeline/query").request.action.Query.query),
    { op: "case", case: reference, limit: 32 },
    "later refreshes reuse the remembered working page limit",
  );
});

test("the history pages locally, newest first, without marking failed or pending entries applied", () => {
  const { node, send } = desk((payload) => {
    const item = payload.records.response.result.case;
    const [failed] = item.participant_actions;
    item.participant_actions = Array.from({ length: 9 }, (_, index) => ({
      ...failed, request_id: `attempt-${index}`, at: index,
      ...(index === 8 ? { state: "pending", error: null } : {}),
    }));
  });
  assert.equal(node("history/0/result").text, "Decision pending.");
  assert.equal(node("history/8/by"), undefined);
  assert.equal(send("older"), undefined);
  assert.match(node("history/0/by").text, /^Tick 0 /);
  assert.match(node("history/0/result").text, /connection has ended/);
  assert.equal(send("newer"), undefined);
  assert.match(node("history/0/by").text, /^Tick 8 /);
});

test("oversized case opens halve page size down to a fitting page and keep controls available", () => {
  const { payload, send, update, node } = desk((payload) => {
    payload.settings_available = true;
    payload.records.response = null;
  });
  const fullCase = fixture.view.state.staff.payload.records.response.result.case;
  const queryOf = (command) => JSON.parse(command.request.action.Query.query);
  const tooLarge = (command) => ({
    request_id: command.request.request_id, query: queryOf(command), result: null, refs: [], cursor: null,
    error: "staff.response_too_large",
  });

  let req = send("open");
  assert.deepEqual(queryOf(req), { op: "case", case: reference, limit: 64 });
  for (const limit of [32, 16, 8]) {
    payload.records.response = tooLarge(req);
    req = update();
    assert.deepEqual(queryOf(req), { op: "case", case: reference, limit });
    assert.ok(node("loading"));
    assert.equal(send("staff/workspace/settings"), undefined);
  }
  payload.records.response = {
    request_id: req.request.request_id, query: queryOf(req),
    result: { kind: "case", case: fullCase, next: "cursor-8" }, refs: [], cursor: "cursor-8", error: null,
  };
  const context = update();
  assert.equal(queryOf(context).op, "context");
  payload.records.response = {
    request_id: context.request.request_id, query: queryOf(context),
    result: { kind: "context", context: { anchor: queryOf(context).anchor }, rows: [] },
    refs: [], cursor: null, error: null,
  };
  assert.equal(update(), undefined);
  assert.ok(node("target"));
  send("target", original);
  assert.ok(node("remove"));

  let more = send("staff/cases/timeline/load-more");
  assert.deepEqual(queryOf(more), { op: "case", case: reference, after: "cursor-8", limit: 8 });
  payload.records.response = tooLarge(more);
  more = update();
  assert.deepEqual(queryOf(more), { op: "case", case: reference, after: "cursor-8", limit: 4 });
  payload.records.response = {
    request_id: more.request.request_id, query: queryOf(more),
    result: { kind: "case", case: { ...fullCase, notes: [{ text: "Page 2 note." }] }, next: "cursor-12" },
    refs: [], cursor: "cursor-12", error: null,
  };
  assert.equal(update(), undefined);
  assert.equal(node("staff/cases/timeline/error"), undefined);
  assert.ok(node("remove"), "participant controls remain available after a halved second page");
  const third = send("staff/cases/timeline/load-more");
  assert.deepEqual(queryOf(third), { op: "case", case: reference, after: "cursor-12", limit: 4 });
});

test("oversized case opens stop at limit 1 without looping and release pending controls", () => {
  const { payload, send, update, node } = desk((payload) => {
    payload.settings_available = true;
    payload.records.response = null;
  });
  const queryOf = (command) => JSON.parse(command.request.action.Query.query);
  const tooLarge = (command) => ({
    request_id: command.request.request_id, query: queryOf(command), result: null, refs: [], cursor: null,
    error: "staff.response_too_large",
  });

  let req = send("open");
  const limits = [queryOf(req).limit];
  while (true) {
    payload.records.response = tooLarge(req);
    const next = update();
    if (!next) break;
    req = next;
    limits.push(queryOf(req).limit);
  }
  assert.deepEqual(limits, [64, 32, 16, 8, 4, 2, 1]);
  assert.equal(update(), undefined, "limit 1 refusal never loops");
  assert.equal(node("loading"), undefined);
  assert.ok(node("target"));
  assert.equal(node("staff/cases/timeline/error")?.text, "staff.response_too_large");
  assert.deepEqual(send("staff/workspace/settings").request.action, { Settings: { offset: 0 } });
});

test("manual case and participant refresh reads halve oversized pages and stop cleanly at limit 1", () => {
  const { payload, send, update, node } = desk((payload) => {
    payload.settings_available = true;
    payload.records.response = null;
  });
  const fullCase = fixture.view.state.staff.payload.records.response.result.case;
  const queryOf = (command) => JSON.parse(command.request.action.Query.query);
  const tooLarge = (command) => ({
    request_id: command.request.request_id, query: queryOf(command), result: null, refs: [], cursor: null,
    error: "staff.response_too_large",
  });

  const open = send("open");
  payload.records.response = {
    request_id: open.request.request_id, query: queryOf(open),
    result: { kind: "case", case: fullCase, next: null }, refs: [], cursor: null, error: null,
  };
  const context = update();
  payload.records.response = {
    request_id: context.request.request_id, query: queryOf(context),
    result: { kind: "context", context: { anchor: queryOf(context).anchor }, rows: [] },
    refs: [], cursor: null, error: null,
  };
  assert.equal(update(), undefined);

  send("target", original);
  send("reason", playerText);
  send("remove");
  const { request } = send("confirm");
  payload.records.response = receipt(request);
  let refresh = update();
  assert.deepEqual(queryOf(refresh), { op: "case", case: reference, limit: 64 });
  for (const limit of [32, 16]) {
    payload.records.response = tooLarge(refresh);
    refresh = update();
    assert.deepEqual(queryOf(refresh), { op: "case", case: reference, limit });
  }
  payload.records.response = {
    request_id: refresh.request.request_id, query: queryOf(refresh),
    result: { kind: "case", case: fullCase, next: null }, refs: [], cursor: null, error: null,
  };
  assert.equal(update(), undefined);
  assert.ok(node("target"));

  let manual = send("staff/cases/timeline/query");
  const manualLimits = [queryOf(manual).limit];
  while (true) {
    payload.records.response = tooLarge(manual);
    const next = update();
    if (!next) break;
    manual = next;
    manualLimits.push(queryOf(manual).limit);
  }
  assert.deepEqual(manualLimits, [16, 8, 4, 2, 1]);
  assert.equal(update(), undefined, "manual refresh stops cleanly at limit 1");
  assert.equal(node("loading"), undefined);
  assert.equal(node("staff/cases/timeline/error")?.text, "staff.response_too_large");
  assert.deepEqual(send("staff/workspace/settings").request.action, { Settings: { offset: 0 } });
});
