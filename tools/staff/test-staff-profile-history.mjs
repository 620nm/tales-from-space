import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { test } from "node:test";

const engine = process.argv[2] ?? process.env.LUNATIC_ENGINE;
if (!engine) throw new Error("Pass the engine checkout path.");
const { build } = await import(pathToFileURL(resolve(engine, "pack-ui/node_modules/esbuild/lib/main.js")));
const output = await build({
  stdin: {
    contents: [
      "export { readStaff } from './staff/model';",
      "export { casePageFor, eventFrom, MAX_CASE_NESTED_ROWS, readRef, rememberRecordResponse, resetRecordCaches, responseCase } from './staff/cases/records';",
      "export { conversationFor, profileView } from './staff/profile/data';",
      "export { historicalEventTime } from './staff/shared/presentation';",
    ].join("\n"),
    resolveDir: fileURLToPath(new URL("../../ui", import.meta.url)),
    loader: "ts",
  },
  alias: { "@lunatic/ui": resolve(engine, "pack-ui/sdk/index.ts") },
  bundle: true, format: "esm", platform: "node", write: false,
});
const { casePageFor, conversationFor, eventFrom, MAX_CASE_NESTED_ROWS, profileView, readRef, readStaff, rememberRecordResponse, resetRecordCaches, responseCase, historicalEventTime } = await import(
  `data:text/javascript;base64,${Buffer.from(output.outputFiles[0].text).toString("base64")}`,
);
globalThis.__lunaticLocale = {
  tag: "en",
  catalog: JSON.parse(await readFile(new URL("../../locale/en.json", import.meta.url))),
};

const fixture = JSON.parse(await readFile(new URL("../../ui/staff/fixtures/staff-profile.json", import.meta.url)));
const liveFixture = JSON.parse(await readFile(new URL("../../ui/staff/fixtures/staff-live.json", import.meta.url)));
const view = fixture.view;
const payload = view.state.staff.payload;
const accountId = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";
payload.current_round = "85";
view.state.staff.round_id = "85";
payload.records.response.result.profile.conversations = [{
  reference: { round: "84", kind: "conversation", id: "7001" },
  account: { round: "", kind: "account", id: accountId },
}];

test("historical case, context and conversation references survive a new round", () => {
  const session = readStaff(view);
  assert(session);
  assert.equal(session.roundId, "85");
  assert.equal(session.cases[0].reference.round, "84");
  assert(session.inspector);
  assert.deepEqual(session.inspector.target, { round: "84", kind: "item", id: "4294967300" });
  assert.equal(session.inspector.found, true);
  assert.equal(session.inspector.tombstone, false);

  const source = eventFrom(payload.selected.audit[0], session.roundId);
  assert(source);
  assert.equal(source.reference.round, "84");
  assert.equal(source.mindRef?.round, "84");

  const profile = profileView(session, accountId);
  assert(profile);
  const conversation = conversationFor(session, profile);
  assert(conversation);
  assert.deepEqual(conversation.reference, { round: "84", kind: "conversation", id: "7001" });
});

test("every item lifecycle row targets the item it speaks for", () => {
  const cases = [
    ["item_destroyed", { item_id: 4294965701 }, "4294965701"],
    ["item_consumed", { item_id: 4294965702 }, "4294965702"],
    ["item_transformed", { item_id: 4294965703 }, "4294965703"],
    ["item_split", { item_id: 4294965704, source_id: 4294965705 }, "4294965704"],
    ["item_merged", { item_id: 4294965706, destination_id: 4294965707 }, "4294965706"],
    ["stack_merged", { source_id: 4294965708, destination_id: 4294965709 }, "4294965709"],
  ];
  for (const [event, fields, target] of cases) {
    const refs = Object.values(fields).map((id) => ({ round: "2", kind: "entity", id: String(id) }));
    const row = {
      reference: { round: "2", kind: "event", id: "200" },
      event_type: event,
      server_id: "history-server",
      created_at_ms: 1789251650531,
      payload: { event, ...fields, seq: 199 },
      refs,
      tick: 199,
      deleted: false,
    };
    const source = eventFrom(row, "3");
    assert(source, event);
    assert.equal(source.target, target, event);
    assert.equal(source.targetRef?.id, target, event);
  }
});

test("historical item spawns keep their root target, timestamp and cursors", () => {
  const timestamp = 1789251650531;
  const refs = [
    4294965721, 4294965722, 4294965723, 4294965724,
    4294965725, 4294965726, 4294965728,
  ].map((id) => ({ round: "2", kind: "entity", id: String(id) }));
  const row = {
    reference: { round: "2", kind: "event", id: "126" },
    event_type: "item_spawned",
    server_id: "history-server",
    created_at_ms: timestamp,
    payload: { event: "item_spawned", item_id: 4294965728, seq: 125 },
    refs,
    tick: 125,
    deleted: false,
  };
  const source = eventFrom(row, "3");
  assert(source);
  assert.equal(source.reference.id, "126");
  assert.equal(source.sourceSeq, "125");
  assert.equal(source.createdAtMs, timestamp);
  assert.equal(source.time, "2026-09-12 22:20:50.531 UTC");
  assert.deepEqual(source.targetRef, refs.at(-1));
  assert.equal(source.target, "4294965728");
  assert.deepEqual(source.refs, refs);

  const copy = JSON.parse(JSON.stringify(view));
  copy.state.staff.round_id = "3";
  copy.state.staff.payload.current_round = "3";
  copy.state.staff.payload.audit = [row];
  const session = readStaff(copy);
  assert(session);
  const parsed = session.audit[0];
  assert(parsed);
  assert.equal(parsed.reference.id, "126");
  assert.equal(parsed.sourceSeq, "125");
  assert.equal(parsed.createdAtMs, timestamp);
  assert.equal(parsed.time, "2026-09-12 22:20:50.531 UTC");
  assert.deepEqual(parsed.targetRef, refs.at(-1));
  assert.equal(parsed.target, "4294965728");
  assert.deepEqual(parsed.refs, refs);
});

test("historical timestamps format deterministically without Date", () => {
  const originalDate = globalThis.Date;
  try {
    globalThis.Date = undefined;
    assert.equal(historicalEventTime(undefined, 0), "1970-01-01 00:00:00.000 UTC");
    assert.equal(historicalEventTime(undefined, -1), "1969-12-31 23:59:59.999 UTC");
    assert.equal(historicalEventTime(undefined, 951782400000), "2000-02-29 00:00:00.000 UTC");
    assert.equal(historicalEventTime(undefined, 1789251650531), "2026-09-12 22:20:50.531 UTC");
    const liveSession = readStaff(liveFixture.view);
    assert(liveSession);
    assert.equal(liveSession.audit.find((event) => event.id === "905")?.time, "2026-09-12 22:20:50.531 UTC");
    assert.equal(historicalEventTime(undefined, -8640000000000001), "—");
    assert.equal(historicalEventTime(undefined, 8640000000000001), "—");
    assert.equal(historicalEventTime(undefined, Number.MAX_SAFE_INTEGER), "—");
    assert.equal(historicalEventTime(undefined, Number.NaN), "—");
  } finally {
    globalThis.Date = originalDate;
  }
});

test("known ids stay typed while future references use the core grammar", () => {
  assert.deepEqual(readRef({ round: "84", kind: "event", id: "901" }, "85"), { round: "84", kind: "event", id: "901" });
  assert.deepEqual(readRef({ round: "84", kind: "virus", id: "spore-alpha" }, "85"), { round: "84", kind: "virus", id: "spore-alpha" });
  assert.equal(readRef({ round: "84", kind: "event", id: "cursor-901" }, "85"), null);
});

test("profile queries retain the server role over ambient identity summaries", () => {
  const copy = JSON.parse(JSON.stringify(view));
  copy.state.staff.payload.records.response.result.profile.identity = {
    id: accountId, username: "Rowan", avatar: "unknown", role: "owner",
  };
  const session = readStaff(copy);
  const ambient = session.profiles.find((profile) => profile.id === accountId);
  assert(ambient);
  ambient.role = "";
  const profile = profileView(session, accountId);
  assert(profile);
  assert.equal(profile.profile.role, "owner");
});


function caseSession() {
  const session = readStaff(view);
  assert(session);
  return session;
}

function setCaseResponse(session, requestId, reference, notes, after) {
  session.records ??= {};
  session.records.response = {
    request_id: requestId, query: { op: "case", case: reference, limit: 64, ...(after ? { after } : {}) },
    refs: [reference], cursor: null,
    result: { kind: "case", case: { reference, label: `Case ${reference.id}`, direct_anchor_history: [],
      case_addressed_events: [], attachments: [], notes, statuses: [], outcomes: [] }, next: null }, error: null,
  };
}

test("case response keeps raw row order and exact requested references", () => {
  resetRecordCaches();
  try {
    const session = caseSession();
    const reference = { round: "85", kind: "case", id: "1801" };
    const first = { first: 1, second: 2 }, sparse = new Array(2);
    sparse[1] = first;
    setCaseResponse(session, "small-1", reference, sparse); rememberRecordResponse(session);
    const duplicate = { first: 1, second: 2 }, reversed = { second: 2, first: 1 };
    setCaseResponse(session, "small-2", reference, [duplicate, reversed, null, 7, ["arbitrary"]], "older"); rememberRecordResponse(session);
    assert.deepEqual(responseCase(session, reference)?.notes, [duplicate, reversed]);
    const raw = casePageFor(session, reference).items[0].notes;
    assert.deepEqual(raw, [undefined, first, reversed, null, 7, ["arbitrary"]]);
    assert.strictEqual(raw[1], first);
    assert.equal(0 in raw, true);
    const received = { round: "85", kind: "case", id: "1802" }, receivedNote = { marker: "received" };
    setCaseResponse(session, "mismatched", received, [receivedNote]);
    assert.deepEqual(responseCase(session)?.notes, [receivedNote]);
    assert.equal(responseCase(session, reference)?.id, reference.id);
    assert.equal(responseCase(session, received)?.id, received.id);
  } finally { resetRecordCaches(); }
});

test("case response dedup is linear, capped after unique rows and reset by round", () => {
  resetRecordCaches();
  try {
    const session = caseSession(), reference = { round: "85", kind: "case", id: "1803" };
    const firstPage = Array.from({ length: 64 }, (_, index) => ({ marker: `linear-first-${index}` }));
    const secondPage = Array.from({ length: 64 }, (_, index) => ({ marker: `linear-second-${index}` }));
    setCaseResponse(session, "linear-1", reference, firstPage); rememberRecordResponse(session);
    setCaseResponse(session, "linear-2", reference, secondPage, "older"); rememberRecordResponse(session);
    const original = JSON.stringify;
    let serializations = 0, parsed;
    try {
      JSON.stringify = function (value, replacer, space) {
        if (value?.marker?.startsWith("linear-")) serializations += 1;
        return original.call(JSON, value, replacer, space);
      };
      parsed = responseCase(session, reference);
    } finally { JSON.stringify = original; }
    const expected = [...firstPage, ...secondPage];
    assert.ok(serializations <= 2 * (expected.length + secondPage.length), String(serializations));
    assert.deepEqual(parsed?.notes, expected);
    assert.deepEqual(casePageFor(session, reference).items[0].notes, expected);

    const cappedRef = { round: "85", kind: "case", id: "1804" };
    const history = Array.from({ length: MAX_CASE_NESTED_ROWS + 8 }, (_, i) => ({ value: String(i), text: String(i) }));
    const load = (offset, rows) => {
      setCaseResponse(session, "cap-" + offset, cappedRef, rows, offset ? String(offset) : null);
      Object.assign(session.records.response.result.case, { statuses: rows, outcomes: rows });
      rememberRecordResponse(session);
    };
    const last = history.length - 48;
    for (let offset = 0; offset < last; offset += 64) load(offset, history.slice(offset, Math.min(last, offset + 64)));
    load(last, history.slice(last - 16));
    const retained = history.slice(-MAX_CASE_NESTED_ROWS);
    for (const key of ["notes", "statuses", "outcomes"]) {
      assert.deepEqual(responseCase(session, cappedRef)[key], retained);
      assert.deepEqual(casePageFor(session, cappedRef).items[0][key], retained);
    }
    assert.equal(responseCase(session, cappedRef).outcome.label, history.at(-1).value);
    load(0, history.slice(0, 64));
    assert.deepEqual(responseCase(session, cappedRef).notes, history.slice(0, 64));
    session.roundId = "86";
    const nextRound = { round: "86", kind: "case", id: cappedRef.id };
    setCaseResponse(session, "round-86", nextRound, [{ marker: "new-round" }]);
    assert.deepEqual(responseCase(session, nextRound)?.notes, [{ marker: "new-round" }]);
    assert.equal(responseCase(session, cappedRef), null);
  } finally { resetRecordCaches(); }
});
