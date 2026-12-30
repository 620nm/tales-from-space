// Drive the shipped staff workspace, then compare its refreshed case history
// against the same decision sequence in the authority's ledger.
import assert from "node:assert/strict";
import {
  ARROW_DOWN, ESCAPE_KEY, delay, ledgerCursor, openSystemMenu, snapshotSeq, stepMenuFocusTo,
  typeKeyDown, waitForBoxGone, waitForBoxKey, waitForControl, waitForLedger, waitForSnapshotSince,
} from "../harness.mjs";
import { receive } from "./profiles.mjs";

const payload = (staff) => typeof staff.payload === "string" ? JSON.parse(staff.payload) : staff.payload;
const result = (staff) => payload(staff)?.records?.response?.result;

async function enter(deps, srv, tab) {
  const since = await snapshotSeq(tab);
  await openSystemMenu(deps, tab);
  await stepMenuFocusTo(deps, tab, "menu/staff/enter");
  await deps.pressEnter(tab);
  const staff = await waitForSnapshotSince(tab, "__staffSnapshots", since,
    (s) => s.allowed && s.active && payload(s)?.participant_control, "staff participant controls");
  assert.equal(staff.operator.id, srv.owner.id);
  const card = payload(staff).profiles.find((profile) => profile.id === srv.player.id);
  assert.ok(card?.session, "the player needs a distinct live session");
  assert.notEqual(card.role, "owner");
  await deps.tapKey(tab, ESCAPE_KEY);
  const cases = await waitForControl(deps, tab, /\/staff\/workspace-nav\/cases$/, "Cases");
  await deps.clickAt(tab, cases.x, cases.y);
  return card.session;
}

export async function exerciseCase(deps, srv, tab, player) {
  const session = await enter(deps, srv, tab);
  const control = (name) => new RegExp("/staff/cases/participant/" + name + "$");
  async function click(name) {
    const box = await waitForControl(deps, tab, control(name), name);
    await deps.clickAt(tab, box.x, box.y);
  }
  async function choosePlayer() {
    // One other account, before the operator. The case keeps it available offline.
    await click("target");
    await delay(150);
    await deps.tapKey(tab, ARROW_DOWN);
    await delay(150);
    await deps.pressEnter(tab);
  }
  async function readCase(since, decisions) {
    const snap = await waitForSnapshotSince(tab, "__staffSnapshots", since, (s) => {
      const page = result(s);
      return page?.kind === "case" && (page.case.participant_actions?.length ?? 0) === decisions;
    }, `case read after ${decisions} decision(s)`);
    return result(snap).case;
  }
  await choosePlayer();
  const before = await snapshotSeq(tab);
  await click("create");
  const opened = await readCase(before, 0);
  assert.ok(opened.direct_anchor_history.some((ref) => ref.kind === "account" && ref.id === srv.player.id));
  await waitForBoxKey(deps, tab, /\/staff\/cases\/timeline\/anchor\/0$/, "case profile");

  const history = [];
  async function decide(button, event, reason) {
    await choosePlayer();
    if (reason) {
      await click("reason");
      await delay(150);
      await typeKeyDown(tab, reason);
      await deps.tapKey(tab, deps.TAB_KEY); // Commit the reason by leaving the field.
      await waitForBoxGone(deps, tab, control("invalid-reason"), "empty reason warning");
    }
    await click(button);
    const since = await snapshotSeq(tab);
    const cursor = await ledgerCursor(srv.apiOrigin, srv.apiSecret);
    await click("confirm");
    const page = await readCase(since, history.length + 1);
    assert.deepEqual(page.reference, opened.reference);
    const decision = page.participant_actions.at(-1);
    assert.equal(decision.author, srv.owner.id);
    assert.equal(decision.profile, srv.player.id);
    assert.equal(decision.state, "succeeded");
    history.push(decision.event);
    assert.deepEqual(page.case_addressed_events, history);
    await waitForLedger(srv.apiOrigin, srv.apiSecret, cursor, (rows) => rows.some((row) =>
      row.event === event && String(row.seq) === decision.event.id && row.profile_id === srv.player.id &&
      (row.refusal ?? row).author === "profile:" + srv.owner.id), event);
    await waitForBoxKey(deps, tab, control("result"), "confirmed case decision");
    return decision.action;
  }

  const removal = "Removal review";
  await receive(player.tab, removal, async () => {
    const action = await decide("remove", "participant_disconnected", removal);
    assert.deepEqual(action, { Disconnect: { session, reason: removal } });
  }, true);
  const reason = "Temporary refusal";
  const action = await decide("refuse", "participant_refused", reason);
  assert.deepEqual(action, { Refuse: { reason, duration_ms: 3_600_000 } });
  await player.join(reason);
  assert.equal(await decide("lift", "participant_refusal_lifted"), "Lift");
  await player.join();
}
