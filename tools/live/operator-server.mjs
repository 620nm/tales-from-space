#!/usr/bin/env node
// From the pack root, run node tools/live/operator-server.mjs "$LUNATIC_ENGINE"
// after baking and building the client, UI, gateway, server and xtask.
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { join } from "node:path";
import {
  PACK, assertCleanConsole, delay, ledgerCursor, loadLiveDeps, openGui, waitForLedger,
} from "./harness.mjs";
import { exerciseCase } from "./operator-server/cases.mjs";
import { withOperatorServer } from "./operator-server/local.mjs";
import { playerTab, receive } from "./operator-server/profiles.mjs";

const deps = await loadLiveDeps();
const french = JSON.parse(await readFile(join(PACK, "server_locale/fr.json"), "utf8"));
const mount = "/pack/lunatic/tfs";

async function request(srv, path, key, expected, body, type = "text/plain") {
  const headers = {};
  if (key) headers.authorization = `Bearer ${key}`;
  if (body !== undefined) headers["content-type"] = type;
  const response = await fetch(srv.apiOrigin + path, {
    headers, method: body === undefined ? "GET" : "POST", body,
    redirect: "error", signal: AbortSignal.timeout(12_000),
  });
  const text = await response.text();
  assert.equal(response.status, expected, `${path} returned ${response.status}, expected ${expected}`);
  if (expected === 200) return JSON.parse(text);
  if (expected === 202) assert.equal(text, "");
}

async function playingRound(srv) {
  for (const end = Date.now() + 60_000; Date.now() < end; await delay(150)) {
    const reply = await fetch(srv.apiOrigin + "/status", { redirect: "error", signal: AbortSignal.timeout(3000) });
    if (reply.status === 503) { await reply.body?.cancel(); continue; }
    assert.equal(reply.status, 200);
    const { round, phase } = await reply.json();
    if (phase === "playing") return round;
  }
  throw Error("Free Build did not start");
}

async function admission(srv, player, round) {
  const refusal = (name) => {
    const line = french["lunatic/tfs:lib.admission." + name];
    assert.ok(line, `French catalog is missing the ${name} refusal`);
    return player.join(line);
  };
  const set = (name, value) => request(srv, "/settings/set", srv.apiSecret, 200,
    JSON.stringify({ round, key: "lunatic/tfs:" + name, value }), "application/json");
  await refusal("allowlist");
  await set("allowed_profiles", [srv.owner, srv.player].map(({ id }) => "pk_" + id));
  await set("population_limit", 1);
  await refusal("full");
  await set("population_limit", 2);
  const since = await ledgerCursor(srv.apiOrigin, srv.apiSecret);
  await player.join();
  await waitForLedger(srv.apiOrigin, srv.apiSecret, since, (rows) => rows.some((row) =>
    row.event === "script_notification_delivered" && row.owner === "lunatic/tfs" &&
    row.audience === "private" && row.recipients === 1), "private welcome for the joining player");
}

async function endpoints(srv, player) {
  const status = await request(srv, mount + "/status", null, 200);
  assert.deepEqual(status, { connected_minds: 2, minds_may_be_truncated: false, population_limit: 2 });
  await request(srv, mount + "/round", null, 401);
  await request(srv, mount + "/round", srv.announce, 401);
  const summary = await request(srv, mount + "/round", srv.summary, 200);
  const { tick, elapsed_seconds, shift_remaining_seconds, ...publicFields } = summary;
  assert.deepEqual(publicFields, status);
  assert.ok(Number.isInteger(tick) && tick > 0 && Number.isFinite(elapsed_seconds) && elapsed_seconds > 0);
  assert.ok(Number.isFinite(shift_remaining_seconds) && shift_remaining_seconds > 0 && shift_remaining_seconds <= 15 * 60);

  const post = (key, expected, line, type) => request(srv, mount + "/announce", key, expected, line, type);
  await post(null, 401, "Unsigned");
  await post(srv.summary, 401, "Wrong scope");
  await post(srv.announce, 415, "{}", "application/json");
  for (const bad of ["\u00a0", "two\nlines", "hidden\u202e"]) await post(srv.announce, 400, bad);
  const line = "é".repeat(256); // Exactly 512 UTF-8 bytes.
  await post(srv.announce, 413, line + "!");
  const since = await ledgerCursor(srv.apiOrigin, srv.apiSecret);
  const localized = french["lunatic/tfs:lib.rounds.announcement"].replace("{text}", line);
  await receive(player.tab, localized, () => post(srv.announce, 202, line));
  await waitForLedger(srv.apiOrigin, srv.apiSecret, since, (rows) => rows.some((row) =>
    row.event === "script_notification_delivered" && row.owner === "lunatic/tfs" &&
    row.audience === "lunatic/tfs:round" && row.recipients === 2), "announcement to both players");
}

await withOperatorServer(deps, async (srv) => {
  const round = await playingRound(srv);
  const owner = await openGui(deps, srv.owner.chrome, srv, { width: 1600, height: 1200 });
  const player = await playerTab(deps, srv);
  try {
    await admission(srv, player, round);
    await endpoints(srv, player);
    await exerciseCase(deps, srv, owner.cdp, player);
    assertCleanConsole(owner, "operator");
    assert.deepEqual(player.tab.errors, []);
    console.log("ok operator-server: allowlist, cap, French refusals, scoped routes, announcement, case removal, refusal, lift and rejoin");
  } finally {
    player.tab.close();
    owner.cdp.close();
  }
});
