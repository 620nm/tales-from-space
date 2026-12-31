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
      "export { caseFlowPending, createCaseRequest, openCaseRequest, resetStaffFlows, staffViewAction } from './staff/flows';",
      "export { readStaff } from './staff/model';",
      "export { casesWorkspace } from './staff/cases';",
      "export { resetStaffLocal, staffLocal } from './staff/actions';",
      "export { cachedCase, contextFullRows, contextPageFor, MAX_CASE_ENTRIES, MAX_CASE_NESTED_ROWS, MAX_CONTEXT_ENTRIES, MAX_CONTEXT_PROFILES, MAX_CONTEXT_ROWS, rememberRecordResponse, resetRecordCaches, responseProfileFor } from './staff/cases/records';",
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
const staffModules = await import(
  `data:text/javascript;base64,${Buffer.from(output.outputFiles[0].text).toString("base64")}`,
);
const { cachedCase, caseFlowPending, casesWorkspace, createCaseRequest, openCaseRequest, readStaff, resetStaffFlows, resetStaffLocal, staffLocal, staffViewAction, contextFullRows, contextPageFor, MAX_CASE_ENTRIES, MAX_CASE_NESTED_ROWS, MAX_CONTEXT_ENTRIES, MAX_CONTEXT_PROFILES, MAX_CONTEXT_ROWS, rememberRecordResponse, resetRecordCaches } = staffModules;
const fixture = JSON.parse(await readFile(new URL("../../ui/staff/fixtures/staff-live.json", import.meta.url))).view;
const caseContextFixture = JSON.parse(await readFile(new URL("../../ui/staff/fixtures/staff-case-context-chain.json", import.meta.url)));
const anchor = { round: "84", kind: "body", id: "4294967297" };
const secondAnchor = { round: "84", kind: "item", id: "4294967300" };
const account = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";
const row = (id, target = anchor) => ({
  reference: { round: "84", kind: "event", id },
  event_type: "staff_test",
  server_id: "server",
  created_at_ms: Number(id),
  tick: Number(id),
  payload: { action: `row ${id}`, target_ref: target },
  refs: [target, { round: "", kind: "account", id: account }],
  account: { round: "", kind: "account", id: account },
  deleted: false,
});
const caseRecord = {
  reference: { round: "84", kind: "case", id: "9001" },
  created_at: 1,
  label: "Fresh case",
  direct_anchor_history: [anchor, secondAnchor],
  case_addressed_events: [],
  attachments: [],
  notes: [],
  statuses: [],
  outcomes: [],
};

function response(payload, requestId, query, result, error = null) {
  payload.records.response = { request_id: requestId, query, refs: [], cursor: null, result, error };
}

function queryOf(action) {
  return JSON.parse(action.request.action.Query.query);
}

function cloneView() {
  return structuredClone(fixture);
}

test("historical case references stay exact while opening", { concurrency: false }, () => {
  resetStaffFlows();
  resetRecordCaches();
  const view = cloneView();
  view.state.staff.round_id = "85";
  view.state.staff.payload.current_round = "85";
  view.state.staff.payload.workspace = "cases";
  const payload = view.state.staff.payload;
  const create = createCaseRequest(readStaff(view), anchor);
  response(payload, create.request.request_id, { op: "create_case" }, { kind: "case_created", case: caseRecord.reference });
  const action = staffViewAction(readStaff(view));
  assert.deepEqual(queryOf(action), { op: "case", case: caseRecord.reference, limit: 64 });
});

test("case workspace shares its context projection in fixture order", { concurrency: false }, () => {
  resetStaffLocal();
  resetRecordCaches();
  const responses = caseContextFixture.steps
    .filter((step) => step.type === "view")
    .map((step) => step.view.state.staff.payload.records?.response)
    .filter(Boolean);
  const caseResponse = responses.find((item) => item.result?.kind === "case");
  const contextResponses = responses.filter((item) => item.result?.kind === "context").map((item) => structuredClone(item));
  assert.ok(caseResponse);
  assert.equal(contextResponses.length, 2, "the fixture keeps its two direct-anchor context pages");

  let profileReads = 0;
  for (const item of contextResponses) {
    const profiles = Array.from({ length: MAX_CONTEXT_PROFILES + 44 }, (_, index) => ({
      id: index === MAX_CONTEXT_PROFILES - 1 ? account : index.toString(16).padStart(64, "0"),
      username: index === MAX_CONTEXT_PROFILES - 1 ? "Rowan" : `Profile ${index}`,
      avatar: "portrait-02",
      role: "player",
    }));
    item.result.profiles = new Proxy(profiles, {
      get(target, property, receiver) {
        if (typeof property === "string" && /^(0|[1-9]\d*)$/.test(property)) profileReads += 1;
        return Reflect.get(target, property, receiver);
      },
    });
  }

  const view = structuredClone(caseContextFixture.steps.at(-1).view);
  const payload = view.state.staff.payload;
  payload.workspace = "cases";
  payload.records.cases = [caseResponse.result.case];
  payload.records.response = caseResponse;
  const session = readStaff(view);
  assert.ok(session);
  for (const response of contextResponses) {
    session.records.response = response;
    rememberRecordResponse(session);
  }
  session.records.response = contextResponses.at(-1);
  staffLocal(session).selectedRef = { round: "84", kind: "event", id: "12" };

  const events = session.events ?? [];
  let scans = 0;
  session.events = new Proxy(events, {
    get(target, key, receiver) {
      if (key === Symbol.iterator) scans++;
      return Reflect.get(target, key, receiver);
    },
  });
  assert.equal(profileReads, 2 * MAX_CONTEXT_PROFILES, "each context reads the raw prefix once on admission");
  profileReads = 0;
  const rendered = casesWorkspace(session);
  assert.equal(scans, 1, "timeline, chain, and selected-event inspector share one history scan");

  const nodes = [rendered];
  for (let index = 0; index < nodes.length; index += 1) nodes.push(...(nodes[index].children ?? []));
  const byId = new Map(nodes.map((node) => [node.id, node]));
  assert.deepEqual(nodes.map((node) => node.id).filter((id) => /^staff\/cases\/event\/\d+$/.test(id)), [
    "staff/cases/event/11",
    "staff/cases/event/12",
  ]);
  assert.equal(byId.get("staff/cases/event/11/profile/username")?.text, "Rowan");
  assert.equal(byId.get("staff/cases/event/12/profile/username")?.text, "Rowan");
  assert.equal(byId.get("staff/cases/event/12/action/name")?.text, "row 12");
  assert.ok(byId.has("staff/cases/event-inspector"), "the exact selected context event remains in the inspector");
  assert.equal(profileReads, MAX_CONTEXT_PROFILES, "both visible events share one capped response page");
});

test("record caches use LRU and per-context bounds", { concurrency: false }, () => {
  resetStaffFlows();
  resetRecordCaches();
  const view = cloneView();
  const session = readStaff(view);
  const payload = view.state.staff.payload;
  const anchors = Array.from({ length: MAX_CONTEXT_ENTRIES }, (_, i) => ({ round: "84", kind: "body", id: String(5000 + i) }));
  for (const [i, item] of anchors.entries()) {
    response(payload, `context-${i}`, { op: "context", anchor: item, limit: 64 }, { kind: "context", context: { anchor: item, next: null }, rows: [row(String(20000 + i), item)], profiles: [] });
    contextFullRows(session, item);
  }
  assert.equal(contextFullRows(session, anchors[0]).length, 1);
  const extra = { round: "84", kind: "body", id: "6000" };
  response(payload, "context-extra", { op: "context", anchor: extra, limit: 64 }, { kind: "context", context: { anchor: extra, next: null }, rows: [row("26000", extra)], profiles: [] });
  contextFullRows(session, extra);
  assert.equal(contextFullRows(session, anchors[0]).length, 1, "recently read context stays hot");
  assert.equal(contextFullRows(session, anchors[1]).length, 0, "oldest untouched context is evicted");
  for (let index = 0; index < MAX_CONTEXT_ENTRIES; index++) {
    contextPageFor(session, { ...extra, id: String(9000 + index) });
  }
  assert.equal(contextFullRows(session, extra).length, 1, "rendering unloaded subjects never evicts a loaded page");

  const crowded = { round: "84", kind: "body", id: "7000" };
  const profiles = Array.from({ length: 300 }, (_, i) => ({ id: i.toString(16).padStart(64, "0"), username: `P${i}`, avatar: "portrait-01", role: "player" }));
  const rows = Array.from({ length: 1100 }, (_, i) => row(String(30000 + i), crowded));
  response(payload, "context-crowded", { op: "context", anchor: crowded, limit: 64 }, { kind: "context", context: { anchor: crowded, next: "more" }, rows, profiles });
  const crowdedPage = contextPageFor(session, crowded);
  assert.equal(crowdedPage.rows.length, MAX_CONTEXT_ROWS);
  assert.equal(crowdedPage.fullRows.length, MAX_CONTEXT_ROWS);
  assert.equal(crowdedPage.profiles.length, MAX_CONTEXT_PROFILES);
  assert.equal(crowdedPage.next, "more", "a full cache still exposes the next server page");

  const paged = { round: "84", kind: "body", id: "7100" };
  for (let page = 0; page < 17; page += 1) {
    const query = { op: "context", anchor: paged, limit: 64, ...(page ? { after: `cursor-${page}` } : {}) };
    response(payload, `context-page-${page}`, query, { kind: "context", context: { anchor: paged, next: `cursor-${page + 1}` }, rows: [row(String(32000 + page), paged)], profiles: [] });
    contextPageFor(session, paged);
  }
  assert.equal(contextPageFor(session, paged).rows.length, 17);
  assert.equal(contextPageFor(session, paged).next, "cursor-17", "sparse pages do not exhaust a page counter");

  const cases = Array.from({ length: MAX_CASE_ENTRIES + 1 }, (_, i) => ({ ...caseRecord, reference: { round: "84", kind: "case", id: String(8000 + i) }, notes: Array.from({ length: MAX_CASE_NESTED_ROWS + 100 }, (_, n) => ({ text: `${i}:${n}` })) }));
  for (const [i, item] of cases.entries()) {
    response(payload, `case-${i}`, { op: "case", case: item.reference, limit: 64 }, { kind: "case", case: item, next: null });
    rememberRecordResponse(session);
    if (i === 1) cachedCase(session, cases[0].reference);
  }
  assert.ok(cachedCase(session, cases[0].reference), "recently read case stays hot");
  assert.equal(cachedCase(session, cases[1].reference), null, "oldest untouched case is evicted");
  assert.equal(cachedCase(session, cases[MAX_CASE_ENTRIES].reference)?.notes.length, MAX_CASE_NESTED_ROWS);
});

test("oversized case and context opening chains halve through all 6 steps to limit 1", { concurrency: false }, () => {
  resetStaffFlows();
  resetRecordCaches();
  const view = cloneView();
  const payload = view.state.staff.payload;
  payload.workspace = "cases";
  payload.records.cases = [caseRecord];
  const session = readStaff(view);

  let action = openCaseRequest(session, session.cases[0]);
  const caseLimits = [queryOf(action).limit];
  for (const expected of [32, 16, 8, 4, 2, 1]) {
    response(payload, action.request.request_id, queryOf(action), null, "staff.response_too_large");
    action = staffViewAction(readStaff(view));
    assert.ok(action, `case read should halve to limit ${expected}`);
    caseLimits.push(queryOf(action).limit);
  }
  assert.deepEqual(caseLimits, [64, 32, 16, 8, 4, 2, 1]);
  response(payload, action.request.request_id, queryOf(action), { kind: "case", case: caseRecord, next: null });
  action = staffViewAction(readStaff(view));
  assert.equal(queryOf(action).op, "context");

  const contextLimits = [queryOf(action).limit];
  while (true) {
    response(payload, action.request.request_id, queryOf(action), null, "staff.response_too_large");
    const next = staffViewAction(readStaff(view));
    if (!next) break;
    action = next;
    contextLimits.push(queryOf(action).limit);
  }
  assert.deepEqual(contextLimits, [64, 32, 16, 8, 4, 2, 1]);
  assert.equal(caseFlowPending(readStaff(view)), false);
  assert.equal(staffViewAction(readStaff(view)), undefined, "context read stops at limit 1 without looping");
});

test("paginated context errors keep the cursor for size refusals and clear it when unusable", { concurrency: false }, () => {
  resetRecordCaches();
  const view = cloneView();
  const payload = view.state.staff.payload;
  const anchor = { round: "84", kind: "body", id: "501" };
  response(payload, "ctx-ok", { op: "context", anchor, limit: 64 }, {
    kind: "context",
    context: { anchor, next: "page-2" },
    rows: [row("25001", anchor)],
    profiles: [],
  });
  rememberRecordResponse(readStaff(view));
  assert.equal(contextPageFor(readStaff(view), anchor).next, "page-2");

  response(payload, "ctx-big", { op: "context", anchor, after: "page-2", limit: 64 }, null, "staff.response_too_large");
  rememberRecordResponse(readStaff(view));
  assert.equal(contextPageFor(readStaff(view), anchor).next, "page-2");

  response(payload, "ctx-dead", { op: "context", anchor, after: "page-2", limit: 32 }, null, "staff.cursor_not_issued");
  rememberRecordResponse(readStaff(view));
  assert.equal(contextPageFor(readStaff(view), anchor).next, null);

  // Re-seed a non-null cursor so clearing on a failed first page is non-vacuous.
  response(payload, "ctx-reseed", { op: "context", anchor, limit: 32 }, {
    kind: "context",
    context: { anchor, next: "page-3" },
    rows: [row("25001", anchor)],
    profiles: [],
  });
  rememberRecordResponse(readStaff(view));
  assert.equal(contextPageFor(readStaff(view), anchor).next, "page-3");

  response(payload, "ctx-first-fail", { op: "context", anchor, limit: 32 }, null, "staff.response_too_large");
  rememberRecordResponse(readStaff(view));
  assert.equal(contextPageFor(readStaff(view), anchor).next, null);
});

console.log("staff flows: create, historical and queued-read response chains");
