#!/usr/bin/env node
// Live browser check for Tales from Space staff session entry/exit and the
// round operator bar (Pause, Resume, Start now) on the real root GPUI wasm
// client during `space_station` preparation (`tests/maps/Box.ron`).
import assert from "node:assert/strict";
import { join } from "node:path";
import {
  ARROW_DOWN,
  ESCAPE_KEY,
  assertCleanConsole,
  createLiveScratch,
  delay,
  ledgerCursor,
  loadLiveDeps,
  openGui,
  openSystemMenu,
  readBoxRect,
  snapshotSeq,
  startDev,
  stepMenuFocusTo,
  typeKeyDown,
  waitForBoxGone,
  waitForBoxKey,
  waitForControl,
  waitForLedger,
  waitForSnapshotSince,
  waitForState,
  waitForStatus,
  withWatchdog,
} from "./harness.mjs";

const deps = await loadLiveDeps();

async function readyLobbyPlayer(cdp, srv) {
  const nameCtrl = await waitForControl(deps, cdp, /\/preparation\/name$/, "preparation/name", 12_000);
  const addCtrl = await waitForControl(deps, cdp, /\/preparation\/add$/, "preparation/add", 5_000);
  const prepCursor = await snapshotSeq(cdp);
  await deps.clickAt(cdp, nameCtrl.x, nameCtrl.y);
  await delay(200);
  await typeKeyDown(cdp, "Operator");
  await delay(150);
  await deps.clickAt(cdp, addCtrl.x, addCtrl.y);
  await delay(250);
  await deps.tapKey(cdp, ARROW_DOWN);
  await delay(150);
  await deps.pressEnter(cdp);
  const draftSnap = await waitForSnapshotSince(
    cdp,
    "__prepSnapshots",
    prepCursor,
    (p) => (p.draft?.name === "Operator" && p.draft?.choices?.ranked?.includes("assistant")) || Boolean(p.issue),
    "accepted draft (Operator + assistant)",
  );
  assert.equal(draftSnap.draft?.name, "Operator", `draft name mismatch: ${JSON.stringify(draftSnap)}`);
  assert.ok(draftSnap.draft?.choices?.ranked?.includes("assistant"), `missing ranked assistant: ${JSON.stringify(draftSnap)}`);

  // Wait for the post-draft lobby tree to paint the ranked assistant row before clicking Ready.
  await waitForBoxKey(deps, cdp, /\/preparation\/ranked\/assistant$/, "preparation/ranked/assistant");
  const readyCtrl = await waitForControl(deps, cdp, /\/preparation\/ready$/, "preparation/ready", 5_000);
  const readySeq = await ledgerCursor(srv.apiOrigin, srv.apiSecret);
  const roundCursor = await snapshotSeq(cdp);
  await deps.clickAt(cdp, readyCtrl.x, readyCtrl.y);
  await waitForLedger(
    srv.apiOrigin,
    srv.apiSecret,
    readySeq,
    (rows) => rows.some((r) => r.event === "ready_changed" && r.ready === true),
    "ready_changed(true)",
  );
  await waitForSnapshotSince(
    cdp,
    "__roundSnapshots",
    roundCursor,
    (r) => r.phase === "preparing" && r.ready >= 1,
    "preparing round with ready >= 1",
  );
}

async function enterStaffViaMenu(cdp, srv) {
  const enterSeq = await ledgerCursor(srv.apiOrigin, srv.apiSecret);
  const staffCursor = await snapshotSeq(cdp);
  await openSystemMenu(deps, cdp);
  await stepMenuFocusTo(deps, cdp, "menu/staff/enter", { backward: true });
  await deps.pressEnter(cdp);
  await waitForLedger(
    srv.apiOrigin,
    srv.apiSecret,
    enterSeq,
    (rows) => rows.some((r) => r.event === "staff_action" && r.action === "enter" && r.active_after === true),
    "staff_action(enter, active_after=true)",
  );
  const staffSnap = await waitForSnapshotSince(
    cdp,
    "__staffSnapshots",
    staffCursor,
    (s) => s.allowed === true && s.active === true,
    "active staff session snapshot",
  );
  assert.equal(staffSnap.allowed, true, "staff session must be allowed");
  assert.equal(staffSnap.active, true, "staff session must be active");
  await deps.tapKey(cdp, ESCAPE_KEY);
  await waitForBoxKey(deps, cdp, /\/staff\/header\/exit$/, "staff/header/exit");
  await waitForBoxKey(deps, cdp, /\/staff\/navigation\/status$/, "staff/navigation/status");
  await waitForBoxKey(deps, cdp, /\/staff\/round\/status$/, "staff/round/status");
  return staffSnap;
}

async function waitForSettledRoundStatusBox(cdp, afterSerial, widthMatches, label, timeoutMs = 8_000) {
  let last = null;
  for (const end = Date.now() + timeoutMs; Date.now() < end; await delay(80)) {
    const snapshot = await deps.packGeometry(cdp);
    if (!snapshot?.rects || snapshot.serial <= afterSerial) continue;
    const boxes = JSON.parse(snapshot.rects)?.boxes ?? {};
    const feedback = Object.entries(boxes).find(([k, b]) => /\/staff\/round\/feedback$/.test(k) && b.w > 0 && b.h > 0);
    const status = Object.entries(boxes).find(([k, b]) => /\/staff\/round\/status$/.test(k) && b.w > 0 && b.h > 0);
    last = { serial: snapshot.serial, feedback: Boolean(feedback), width: status?.[1]?.w ?? null };
    if (!feedback && status && widthMatches(status[1].w)) {
      return { key: status[0], box: status[1], serial: snapshot.serial };
    }
  }
  throw Error(`timed out waiting for ${label}; last=${JSON.stringify(last)}`);
}

async function runStaffRoundFlow(chrome, scratch) {
  const srv = await startDev(deps, scratch.dir, "staff-round", {
    mode: "space_station",
    mapRel: "tests/maps/Box.ron",
    playtest: false,
    scratch,
  });
  let cdp;
  try {
    const tab = await openGui(deps, chrome, srv);
    cdp = tab.cdp;

    const initialStatus = await waitForStatus(
      srv.apiOrigin,
      (s) => s.phase === "preparing",
      "initial preparing status",
    );
    assert.equal(initialStatus.phase, "preparing", `expected preparing phase, got ${JSON.stringify(initialStatus)}`);

    await readyLobbyPlayer(cdp, srv);
    const enteredStaff = await enterStaffViaMenu(cdp, srv);

    // Pause: verify ledger row, round snapshot paused=true, staff revision settled, and status width growth.
    const statusBeforePause = await readBoxRect(deps, cdp, /\/staff\/round\/status$/);
    assert.ok(statusBeforePause, "staff/round/status box present before Pause");
    const pauseCtrl = await waitForControl(deps, cdp, /\/staff\/round\/pause$/, "staff/round/pause", 10_000);
    const pauseSeq = await ledgerCursor(srv.apiOrigin, srv.apiSecret);
    const pauseCursor = await snapshotSeq(cdp);
    await deps.clickAt(cdp, pauseCtrl.x, pauseCtrl.y);
    await waitForLedger(
      srv.apiOrigin,
      srv.apiSecret,
      pauseSeq,
      (rows) => rows.some((r) => r.event === "round_controlled" && r.action === "pause" && r.applied === true),
      "round_controlled(pause, applied=true)",
    );
    const pausedRound = await waitForSnapshotSince(
      cdp,
      "__roundSnapshots",
      pauseCursor,
      (r) => r.phase === "preparing" && r.paused === true,
      "paused preparing round snapshot",
    );
    assert.equal(pausedRound.paused, true, "round snapshot must report paused=true");
    const staffAfterPause = await waitForSnapshotSince(
      cdp,
      "__staffSnapshots",
      pauseCursor,
      (s) => s.active === true && s.revision !== enteredStaff.revision,
      "staff revision bump after Pause",
    );
    const statusPaused = await waitForSettledRoundStatusBox(
      cdp,
      statusBeforePause.serial,
      (w) => w > statusBeforePause.box.w + 20,
      `settled Pause status width (before=${statusBeforePause.box.w}) and cleared feedback`,
    );

    // Resume: verify ledger row, round snapshot paused=false, staff revision settled, and status width shrinks back.
    const resumeCtrl = await waitForControl(deps, cdp, /\/staff\/round\/resume$/, "staff/round/resume", 10_000);
    const resumeSeq = await ledgerCursor(srv.apiOrigin, srv.apiSecret);
    const resumeCursor = await snapshotSeq(cdp);
    await deps.clickAt(cdp, resumeCtrl.x, resumeCtrl.y);
    await waitForLedger(
      srv.apiOrigin,
      srv.apiSecret,
      resumeSeq,
      (rows) => rows.some((r) => r.event === "round_controlled" && r.action === "resume" && r.applied === true),
      "round_controlled(resume, applied=true)",
    );
    const resumedRound = await waitForSnapshotSince(
      cdp,
      "__roundSnapshots",
      resumeCursor,
      (r) => r.phase === "preparing" && r.paused === false,
      "resumed preparing round snapshot",
    );
    assert.equal(resumedRound.paused, false, "round snapshot must report paused=false");
    const staffAfterResume = await waitForSnapshotSince(
      cdp,
      "__staffSnapshots",
      resumeCursor,
      (s) => s.active === true && s.revision !== staffAfterPause.revision,
      "staff revision bump after Resume",
    );
    const statusResumed = await waitForSettledRoundStatusBox(
      cdp,
      statusPaused.serial,
      (w) => w < statusPaused.box.w - 20,
      `settled Resume status width (paused=${statusPaused.box.w}) and cleared feedback`,
    );
    assert.ok(statusResumed.box.w < statusPaused.box.w - 20);

    // Start now: verify round advances out of Preparing into Playing with a seated player entity.
    const startCtrl = await waitForControl(deps, cdp, /\/staff\/round\/start_now$/, "staff/round/start_now", 10_000);
    const startSeq = await ledgerCursor(srv.apiOrigin, srv.apiSecret);
    const startCursor = await snapshotSeq(cdp);
    await deps.clickAt(cdp, startCtrl.x, startCtrl.y);
    await waitForLedger(
      srv.apiOrigin,
      srv.apiSecret,
      startSeq,
      (rows) => rows.some((r) => r.event === "round_controlled" && r.action === "start_now" && r.applied === true)
        && rows.some((r) => r.event === "round_began"),
      "round_controlled(start_now, applied=true) and round_began",
    );
    await waitForStatus(srv.apiOrigin, (s) => s.phase === "playing", "playing status after Start now");
    await waitForSnapshotSince(
      cdp,
      "__roundSnapshots",
      startCursor,
      (r) => r.phase === "playing",
      "playing round snapshot after Start now",
    );
    await waitForSnapshotSince(
      cdp,
      "__staffSnapshots",
      startCursor,
      (s) => s.active === true && s.revision !== staffAfterResume.revision,
      "staff revision bump after Start now",
    );
    const liveState = await waitForState(
      deps,
      srv.apiOrigin,
      srv.apiSecret,
      (st) => Number.isInteger(st?.sessions?.[0]?.entity) && st.sessions[0].entity > 0,
      "seated player entity after Start now",
    );
    assert.ok(liveState.sessions[0].entity > 0, "ready player must be seated once round starts");

    // Staff session probe cleanup: exit staff mode back to the ordinary gameplay HUD.
    const exitCtrl = await waitForControl(deps, cdp, /\/staff\/header\/exit$/, "staff/header/exit", 10_000);
    const exitSeq = await ledgerCursor(srv.apiOrigin, srv.apiSecret);
    const staffViewCursor = await snapshotSeq(cdp);
    await deps.clickAt(cdp, exitCtrl.x, exitCtrl.y);
    await waitForLedger(
      srv.apiOrigin,
      srv.apiSecret,
      exitSeq,
      (rows) => rows.some((r) => r.event === "staff_action" && r.action === "exit" && r.active_after === false),
      "staff_action(exit, active_after=false)",
    );
    await waitForBoxGone(deps, cdp, /\/staff\/header\/exit$/, "staff/header/exit");
    await waitForBoxGone(deps, cdp, /\/staff\/round\/pause$/, "staff/round/pause");
    await waitForBoxKey(deps, cdp, /\/hand\/0\/pick$/, "ordinary HUD hand/0/pick after staff exit");
    await waitForBoxKey(deps, cdp, /\/chat$/, "ordinary HUD chat after staff exit");
    await waitForSnapshotSince(
      cdp,
      "__staffViewSnapshots",
      staffViewCursor,
      (active) => active === false,
      "staff_view=false after staff exit",
    );

    assertCleanConsole(tab, "staff-round-live");
  } finally {
    cdp?.close();
    srv.untrack();
    await deps.stopChild(srv.child).catch(() => {});
  }
}

async function main() {
  const scratch = await createLiveScratch("staff-round-live");
  const chrome = await deps.launchChrome({ profileDir: join(scratch.dir, "chrome") });
  if (!chrome) throw Error("no Chromium binary found (set CHROME)");
  const untrackChrome = scratch.track(() => { try { chrome.process?.kill("SIGTERM"); } catch {} });
  try {
    await withWatchdog("staff-round-live", 180_000, () => runStaffRoundFlow(chrome, scratch));
    console.log("ok    staff-round-live (staff menu entry, pause, resume, start-now -> playing, staff exit -> HUD)");
  } finally {
    untrackChrome();
    await chrome.stop().catch(() => {});
    await scratch.release();
  }
}

main().catch((err) => {
  console.error(`FAIL  staff-round-live: ${err.message}`);
  process.exitCode = 1;
});
