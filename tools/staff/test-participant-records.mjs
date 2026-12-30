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
      "export { LIMITS, validateTree } from '@engine-contract';",
      "export { default as ui } from './staff/main';",
      "export { recordButton } from './staff/actions';",
      "export { readStaff } from './staff/model';",
      "export { caseFlowPending, openCaseRequest, openedCase, resetStaffFlows, staffViewAction } from './staff/flows';",
      "export { cachedCase, caseAccountIds, caseFromRaw, casePageFor, caseQuery, MAX_CASE_NESTED_ROWS, resetRecordCaches } from './staff/cases/records';",
      "export { resetActionScope, staffRequest } from './staff/shared/actions';",
    ].join("\n"),
    resolveDir: fileURLToPath(new URL("../../ui", import.meta.url)),
    loader: "ts",
  },
  alias: {
    "@engine-contract": resolve(engine, "pack-ui/contract/contract.ts"),
    "@lunatic/ui": resolve(engine, "pack-ui/sdk/index.ts"),
    "@lunatic/pack-ui": resolve(engine, "pack-ui/sdk"),
  },
  bundle: true, format: "esm", platform: "node", write: false,
});
const {
  LIMITS, validateTree,
  ui, readStaff, recordButton, caseFlowPending, openCaseRequest, openedCase, resetStaffFlows, staffViewAction,
  cachedCase, caseAccountIds, caseFromRaw, casePageFor, caseQuery, MAX_CASE_NESTED_ROWS,
  resetRecordCaches, resetActionScope, staffRequest,
} = await import(`data:text/javascript;base64,${Buffer.from(output.outputFiles[0].text).toString("base64")}`);

const operator = "a".repeat(64);
const player = "b".repeat(64);
const card = { id: player, username: "Vale", avatar: "portrait-02", role: "player" };
const socket = "18446744073709551615";
const reference = { round: "17", kind: "case", id: "9007199254740993" };
const anchor = { round: "", kind: "account", id: player };
const event = { round: "18", kind: "event", id: "9007199254740995" };
const summary = { reference, label: null, direct_anchor_history: [anchor] };
const decision = {
  request_id: "remove", author: operator, profile: player, at: 20, state: "succeeded",
  action: { Disconnect: { session: socket, reason: "End of play" } }, event, error: null,
};

beforeEach(() => {
  resetActionScope();
  resetStaffFlows();
  resetRecordCaches();
});

function view() {
  return { state: { staff: {
    round_id: "19", revision: "4", allowed: true, active: true, control_held: false, frozen: false,
    payload: { participant_control: true, profiles: [], records: { cases: [summary], response: null } },
  } } };
}

function reply(session, command, item, next = null, requestId = command.request.request_id) {
  session.records.response = {
    request_id: requestId,
    query: JSON.parse(command.request.action.Query.query),
    result: { kind: "case", case: item, next },
    error: null,
  };
  return staffViewAction(session);
}

test("a deep snapshot discloses every current transport only to active controllers", () => {
  const snapshot = view();
  const staff = snapshot.state.staff;
  const payload = staff.payload;
  payload.profiles = ["2", socket, 2, "02", "18446744073709551616"].map((session) => ({ ...card, session }));
  staff.payload = JSON.stringify(payload);
  const session = readStaff(snapshot);
  assert.equal(session.participantControl, true);
  assert.deepEqual(session.profiles.map((profile) => profile.session), ["2", socket, undefined, undefined, undefined]);
  staff.payload = payload;
  payload.profiles = [{ ...card, session: "3" }];
  assert.deepEqual(readStaff(snapshot).profiles.map((profile) => profile.session), ["3"]);
  for (const [allowed, active, grant] of [[false, true, true], [true, false, true], [true, true, "true"]]) {
    Object.assign(staff, { allowed, active });
    payload.participant_control = grant;
    const observed = readStaff(snapshot);
    assert.equal(observed.participantControl, false);
    assert.equal(observed.profiles[0].session, undefined);
  }
});

test("only the requested historical case supplies decisions and context targets", () => {
  const session = readStaff(view());
  assert.equal(session.cases[0].title, "bbbbbbbb…bbbbbb");
  const open = openCaseRequest(session, session.cases[0]);
  const detailed = { ...summary, label: "Review", participant_actions: [decision], case_addressed_events: [event] };
  assert.equal(reply(session, open, detailed, null, "foreign"), undefined);
  assert.equal(cachedCase(session, reference), null);
  assert.equal(caseFlowPending(session), true);
  const context = reply(session, open, detailed);
  assert.deepEqual(JSON.parse(context.request.action.Query.query).anchor, anchor);
  session.records.response = null;
  const opened = openedCase(session);
  assert.deepEqual(opened.reference, reference);
  assert.equal(opened.title, "Review");
  assert.deepEqual(opened.participantActions, [decision]);
  assert.deepEqual(opened.addressedEvents, [event]);
  assert.deepEqual(caseAccountIds(opened), [player]);

  const refresh = openCaseRequest(session, opened);
  const other = { ...reference, round: session.roundId };
  assert.equal(reply(session, refresh, { ...detailed, reference: other }), undefined);
  assert.equal(cachedCase(session, other), null);
  assert.equal(cachedCase(session, reference), null);
  assert.equal(caseFlowPending(session), false);
});

function caseDesk(cases) {
  ui.onView({ state: {} });
  const raw = view();
  const staff = raw.state.staff;
  staff.operator = { ...card, id: operator, role: "owner" };
  staff.payload.workspace = "cases";
  const { records } = staff.payload;
  records.cases = cases;
  const draw = () => {
    const compact = JSON.stringify(ui.render(raw));
    const bytes = Buffer.byteLength(compact);
    assert.ok(bytes <= LIMITS.bridge, `staff tree used ${bytes} of ${LIMITS.bridge} bytes`);
    const nodes = [validateTree(JSON.parse(compact))];
    for (const node of nodes) nodes.push(...(node.children ?? []));
    return new Map(nodes.map((node) => [node.id, node]));
  };
  let tree;
  const get = (name) => tree.get(`staff/cases/${name}`);
  const send = (name, value) => {
    const id = get(name)?.event;
    assert.ok(id, name);
    const action = ui.onEvent({ id, type: value === undefined ? "activate" : "change", value }, raw)?.action;
    tree = draw();
    return action;
  };
  const query = (command) => JSON.parse(command.request.action.Query.query);
  const deliver = (command, result) => {
    records.response = { request_id: command.request.request_id, query: query(command), result, error: null };
    const follow = ui.onView(raw)?.action;
    tree = draw();
    return follow;
  };
  const filter = (ref) => {
    const { event: id } = recordButton("staff/filter-test", ref, false);
    assert.equal(ui.onEvent({ id, type: "activate" }, raw)?.action, undefined);
    tree = draw();
  };
  ui.onView(raw);
  tree = draw();
  return { get, send, deliver, query, raw, filter };
}

test("a large target list keeps exact case profiles and sessions across paging and search", () => {
  const { get, send, deliver, raw } = caseDesk([summary]);
  const { payload } = raw.state.staff;
  const key = (n) => n.toString(16).padStart(64, "0");
  const shared = key(500);
  payload.profiles = Array.from({ length: 500 }, (_, i) => ({
    ...card, id: i < 498 ? key(i + 1) : shared, username: i < 498 ? `Crew ${i}` : "Solène",
    session: i === 499 ? socket : String(i + 1),
  }));
  payload.profiles_next = shared;
  const history = Array.from({ length: MAX_CASE_NESTED_ROWS }, (_, i) => ({
    ...decision, request_id: String(i), profile: i ? "e" + key(i).slice(1) : player,
  }));
  const page = (offset) => ({
    kind: "case", case: { ...summary, participant_actions: history.slice(offset, offset + 64) },
    next: offset + 64 < history.length ? String(offset + 64) : null,
  });
  const context = deliver(send(`select/${reference.id}`), page(0));
  deliver(context, { kind: "context", context: { anchor }, rows: [] });
  for (let offset = 64; offset < history.length; offset += 64) deliver(send("timeline/load-more"), page(offset));

  const target = "participant/target";
  const values = () => get(target).children.map((option) => option.value);
  const live = `${shared}/${socket}`;
  const historical = history.at(-1).profile;
  assert.equal(get(`${target}/page/range`).text, "1–16 of 1500");
  assert.equal(values().length, 17);
  assert.ok(get(`${target}/partial`));
  send(target, live);
  assert.equal(get(target).value, "", "an unseen option cannot replace the selection");
  send(`${target}/page/last`);
  assert.equal(get(`${target}/page/range`).text, "1489–1500 of 1500");
  assert.match(get(target).children.at(-1).text, /Connection unknown/);
  send(target, `${historical}/`);
  assert.equal(get("participant/remove"), undefined, "historical sessions cannot be disconnected");
  send("participant/lift");
  assert.equal(get("participant/profile").text, historical);
  assert.match(get("participant/target-name").text, /Connection unknown/);
  send("participant/cancel");
  send(`${target}/filter`, "crew");
  assert.equal(get(`${target}/page/range`).text, "1–16 of 498");
  assert.equal(get(target).value, `${historical}/`);
  assert.equal(values().length, 18, "only the selection can accompany a full page and prompt");
  send(`${target}/filter`, " SOLÈNE ");
  assert.deepEqual(values(), ["", `${historical}/`, `${shared}/499`, live]);
  send(target, live);
  send("participant/reason", "Check in");
  send(`${target}/filter`, "no such name");
  assert.ok(get(`${target}/empty`));
  assert.equal(get(target).value, live);
  send(`${target}/filter`, historical.toUpperCase());
  assert.deepEqual(values(), ["", live, `${historical}/`]);
  send(`${target}/filter`, socket);
  assert.deepEqual(values(), ["", live]);
  send(`${target}/filter`, "");
  send(`${target}/page/next`);
  assert.equal(get("participant/reason").value, "Check in");
  send("participant/remove");
  assert.deepEqual(send("participant/confirm").request.action, {
    Participant: { case: reference, profile: shared, action: { Disconnect: { session: socket, reason: "Check in" } } },
  });
  ui.onView({ state: {} });
});

test("staff can open and lift an offline refusal beyond the first 100 cases", () => {
  const rows = Array.from({ length: 127 }, (_, i) => ({ reference: { ...reference, id: String(i + 1) } }));
  const { get, send, deliver, query } = caseDesk(rows.slice(0, 100));
  assert.ok(get("select/100"));
  assert.equal(get("rail/load-more"), undefined);
  const first = send("rail/first");
  assert.deepEqual(query(first), { op: "cases", limit: 64 });
  const start = { kind: "cases", items: rows.slice(0, 64), next: "64" };
  deliver(first, start);
  assert.equal(get("select/100"), undefined);
  const second = send("rail/load-more");
  assert.deepEqual(query(second), { op: "cases", after: "64", limit: 64 });
  const remote = summary;
  deliver(second, { kind: "cases", items: [...rows.slice(64), remote], next: reference.id });
  deliver(first, start);
  assert.equal(get("select/1"), undefined, "a late first page cannot replace the second");
  assert.equal(get(`select/${reference.id}`).text, `${reference.id} · bbbbbbbb…bbbbbb`);
  send("filter", player);
  assert.ok(get(`select/${reference.id}`), "search accepts a full profile key");
  assert.equal(get("select/65"), undefined);
  send("filter", "");
  const open = send(`select/${reference.id}`);
  assert.deepEqual(query(open).case, reference);
  const refusal = { ...decision, action: { Refuse: { reason: "Review", duration_ms: null } } };
  const context = deliver(open, { kind: "case", case: { ...remote, participant_actions: [refusal] } });
  assert.deepEqual(query(context).anchor, anchor);
  deliver(context, { kind: "context", context: { anchor }, rows: [] });
  assert.ok(get("select/65"), "the current directory survives detail and context reads");
  const third = send("rail/load-more");
  assert.equal(query(third).after, reference.id);
  const last = { reference: { ...reference, id: "9007199254740994" } };
  deliver(third, { kind: "cases", items: [last], next: null });
  assert.equal(get("rail/load-more"), undefined);
  assert.equal(get("select/65"), undefined);
  assert.ok(get(`select/${last.reference.id}`));
  assert.ok(get(`select/${reference.id}`), "the opened case stays pinned on another page");
  assert.ok(get("participant/history/0"));
  send("participant/target", `${player}/`);
  send("participant/lift");
  assert.deepEqual(send("participant/confirm").request.action, { Participant: { case: reference, profile: player, action: "Lift" } });
  ui.onView({ state: {} });
});

test("history separates failure and uncertainty from a confirmed control event", () => {
  const failed = { ...decision, request_id: "stale", state: "failed", event: null, error: "staff.stale_session" };
  const indefinite = { ...decision, request_id: "block", state: "pending", event: null,
    action: { Refuse: { reason: "Review", duration_ms: null } } };
  const unknown = { ...decision, request_id: "lift", state: "unknown", event: null, action: "Lift" };
  const timed = { ...decision, request_id: "timed", action: { Refuse: { reason: "Review", duration_ms: 3600000 } } };
  const item = caseFromRaw({ ...summary, participant_actions: [
    failed, indefinite, unknown, timed,
    { ...decision, event: null },
    { ...decision, event: { ...event, id: 7 } },
    { ...decision, action: { Disconnect: { session: 2, reason: "Wrong type" } } },
    { ...failed, event },
    { ...indefinite, action: { Refuse: { reason: "Wrong duration", duration_ms: 0 } } },
  ] }, "19");
  assert.deepEqual(item.participantActions, [
    failed, { ...indefinite, action: { Refuse: { reason: "Review" } } }, unknown, timed,
  ]);
  assert.deepEqual(item.outcomes, []);
});

test("an exact event filter searches every page and distinguishes repeated sequences", () => {
  const { get, send, deliver, filter } = caseDesk([summary]);
  const earlier = { ...event, id: "7" };
  const recent = { ...earlier, round: "19" };
  const refs = [earlier, recent, ...Array.from({ length: 17 }, (_, i) => ({ ...event, id: String(100 + i) }))];
  const context = deliver(send(`select/${reference.id}`), {
    kind: "case", case: { ...summary, case_addressed_events: refs },
  });
  deliver(context, {
    kind: "context", context: { anchor },
    rows: refs.map((reference, i) => ({ reference, action: "Visit", time: String(i).padStart(3, "0") })),
  });
  assert.ok(get("event/18-7"));
  assert.ok(get("event/7"));
  send("timeline/page/next");
  assert.equal(get("event/18-7"), undefined);
  filter(earlier);
  assert.equal(get("timeline/page"), undefined);
  assert.equal(get("event/7"), undefined);
  assert.deepEqual(send("event/18-7").request.action.Inspect.target, earlier);
  send("timeline/filter/clear");
  assert.deepEqual(send("event/7").request.action.Inspect.target, recent);
  ui.onView({ state: {} });
});

test("case paging retains a bounded window and updates a decision only for its author", () => {
  const session = readStaff(view());
  const item = session.cases[0];
  const query = (after) => staffRequest(session, caseQuery(session, item, after));
  const page = (participant_actions) => ({ ...summary, participant_actions });
  const open = openCaseRequest(session, item);
  const first = query();
  reply(session, open, page([decision]));
  assert.equal(caseFlowPending(session), false, "a newer read retires the opening request");
  assert.equal(cachedCase(session, reference), null);
  const pending = { ...decision, state: "pending", event: null };
  const other = { ...pending, author: "c".repeat(64) };
  reply(session, first, page([pending, other]), socket);
  const second = query(casePageFor(session, reference).next);
  assert.equal(JSON.parse(second.request.action.Query.query).after, socket);
  reply(session, second, page([decision]), "3");
  reply(session, first, page([pending]), socket);
  assert.deepEqual(cachedCase(session, reference).participantActions, [decision, other]);
  assert.equal(casePageFor(session, reference).next, "3");

  const count = MAX_CASE_NESTED_ROWS + 64;
  for (let index = 0; index < count; index += 64) {
    const rows = Array.from({ length: Math.min(64, count - index) }, (_, n) =>
      ({ ...pending, request_id: String(index + n) }));
    reply(session, query(casePageFor(session, reference).next), page(rows), String(index + 64));
  }
  const entries = cachedCase(session, reference).participantActions;
  assert.equal(entries.length, MAX_CASE_NESTED_ROWS);
  assert.equal(entries[0].request_id, "64");
  assert.equal(entries.at(-1).request_id, String(count - 1));
  assert.deepEqual(casePageFor(session, reference).items[0].participant_actions, entries);
  reply(session, query(), page([decision]));
  assert.deepEqual(cachedCase(session, reference).participantActions, [decision]);
  session.roundId = "20";
  assert.equal(cachedCase(session, reference), null);
});

test("a long case renders both evidence lists and a paged timeline through cache overflow", async () => {
  const { get, send, deliver, query, raw } = caseDesk([summary]);
  const total = MAX_CASE_NESTED_ROWS + 64;
  const events = Array.from({ length: total }, (_, i) => ({ ...event, id: String(i + 1) }));
  const casePage = (offset) => {
    const refs = events.slice(offset, offset + 64);
    return {
      kind: "case", next: offset + 64 < total ? String(offset + 64) : null,
      case: { ...summary, case_addressed_events: refs, participant_actions: refs.map((event) =>
        ({ ...decision, request_id: event.id, event })) },
    };
  };
  const contextPage = (offset) => ({
    kind: "context", context: { anchor, next: offset + 64 < total ? String(offset + 64) : null },
    profiles: [card], rows: events.slice(offset, offset + 64).map((ref) => ({
      reference: ref, time: ref.id.padStart(5, "0"), action: "Decision", account_id: player, target: "Session",
    })),
  });
  const open = send(`select/${reference.id}`);
  const context = deliver(open, casePage(0));
  deliver(context, contextPage(0));
  for (let offset = 64; offset < total; offset += 64) {
    const readCase = send("timeline/load-more");
    assert.equal(query(readCase).after, String(offset));
    deliver(readCase, casePage(offset));
    const readContext = send("timeline/context-load-more/0");
    assert.equal(query(readContext).after, String(offset));
    deliver(readContext, contextPage(offset));
  }
  deliver(open, casePage(0));
  deliver(context, contextPage(0));
  const session = readStaff(raw);
  const retained = events.slice(-MAX_CASE_NESTED_ROWS);
  assert.deepEqual(cachedCase(session, reference).addressedEvents, retained);
  assert.deepEqual(casePageFor(session, reference).items[0].case_addressed_events, retained);
  assert.ok(get("timeline/case-limit"));
  assert.ok(get("timeline/context-limit"));
  assert.equal(get("timeline/load-more"), undefined);
  assert.equal(get("timeline/context-load-more/0"), undefined);
  assert.ok(get("event/18-65"));
  assert.equal(get("event/18-64"), undefined);
  assert.ok(get("participant/history/0/result").text.includes(String(total)));
  assert.equal(get("rail/page/range").text, "1–16 of 1001");
  assert.equal(get("rail/page/range").text, get("chain/page/range").text);
  assert.equal(get("timeline/page/range").text, "1–16 of 1000");
  assert.equal(send("rail/page/next"), undefined);
  assert.equal(get("chain/page/range").text, "17–32 of 1001");
  send("chain/page/previous");
  assert.equal(get("rail/page/previous"), undefined);
  send("chain/page/last");
  assert.equal(get("rail/page/next"), undefined);
  assert.equal(get("rail/ref/1000").text, get("chain/ref/1000").text);
  assert.deepEqual(send("rail/ref/1000").request.action.Inspect.target, events.at(-1));
  send("timeline/page/last");
  assert.ok(get(`event/18-${total}`));
  assert.ok(get("event-inspector"), "the selected exact event survives local navigation");
  assert.equal(get("timeline/page/next"), undefined);
  send("timeline/page/first");
  assert.ok(get("event-inspector"), "the inspector still sees off-page events");
  assert.deepEqual(send("chain/ref/1000").request.action.Inspect.target, events.at(-1));

  const english = globalThis.__lunaticLocale;
  const french = JSON.parse(await readFile(new URL("../../locale/fr.json", import.meta.url)));
  try {
    globalThis.__lunaticLocale = { ...english, tag: "fr", catalog: { ...english.catalog, ...french } };
    send("rail/page/previous");
    for (const section of ["rail", "chain", "timeline"]) {
      assert.equal(get(`${section}/page`).style.flexWrap, "wrap");
      assert.equal(get(`${section}/page/next`).text, "Suivant");
      assert.match(get(`${section}/page/next`).label, / · Suivant$/);
      assert.match(get(`${section}/page/range`).text, / sur 100[01]$/);
    }
  } finally {
    globalThis.__lunaticLocale = english;
  }

  const restart = send("timeline/query");
  assert.equal(query(restart).after, undefined);
  deliver(restart, casePage(0));
  assert.equal(get("rail/page/range").text, "1–16 of 65");
  const reload = send("timeline/anchor/0");
  assert.equal(query(reload).after, undefined);
  deliver(reload, contextPage(0));
  assert.equal(get("timeline/page/range").text, "1–16 of 64");
  assert.ok(get("event/18-1"));
  ui.onView({ state: {} });
});
