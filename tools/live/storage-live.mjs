#!/usr/bin/env node
// Live browser check for Tales from Space storage tray click and real pointer
// drag on the real root GPUI wasm client (`free_build` on `cold_outpost.ron`,
// where the spawned engineer wears a stocked backpack with 4 initial items).
import assert from "node:assert/strict";
import { join } from "node:path";
import {
  assertCleanConsole,
  createLiveScratch,
  dragBetween,
  ledgerCursor,
  loadLiveDeps,
  openGui,
  snapshotSeq,
  startDev,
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

function seatedPlayer(state) {
  const id = state?.sessions?.[0]?.entity;
  if (!Number.isInteger(id) || id <= 0) return null;
  const entity = (state?.entities ?? []).find((e) => e.entity === id);
  return entity ? { id, entity } : null;
}

function backContents(inv) {
  const slot = inv?.seats?.worn?.indexOf("back") ?? -1;
  if (slot < 0) return null;
  const row = (inv?.equipment ?? []).find((entry) => entry.slot === slot);
  return Array.isArray(row?.contents) ? row.contents : null;
}

async function runStorageFlow(chrome, scratch) {
  const srv = await startDev(deps, scratch.dir, "storage", {
    mode: "free_build",
    mapRel: "tests/maps/cold_outpost.ron",
    playtest: true,
    scratch,
  });
  let cdp;
  try {
    const tab = await openGui(deps, chrome, srv);
    cdp = tab.cdp;

    const initialStatus = await waitForStatus(
      srv.apiOrigin,
      (s) => s.phase === "playing" && (s.players ?? 0) >= 1,
      "playing status with seated player",
    );
    assert.equal(initialStatus.item_anomalies ?? 0, 0, `unexpected initial item_anomalies: ${JSON.stringify(initialStatus)}`);
    assert.equal(initialStatus.ledger_sink_fault ?? null, null, `unexpected ledger_sink_fault: ${JSON.stringify(initialStatus)}`);

    const initial = await waitForState(
      deps,
      srv.apiOrigin,
      srv.apiSecret,
      (st) => {
        const player = seatedPlayer(st);
        return Boolean(player && Array.isArray(player.entity.hands) && player.entity.hands.length >= 2
          && player.entity.hands[0] === null && player.entity.hands[1] === null);
      },
      "seated engineer with empty hands",
    );
    const playerId = seatedPlayer(initial).id;

    const initialInv = await waitForSnapshotSince(
      cdp,
      "__inventorySnapshots",
      0,
      (inv) => Array.isArray(inv.hands) && inv.hands[0] === null && inv.hands[1] === null
        && (backContents(inv)?.length ?? 0) === 4,
      "initial inventory with 4 items in worn backpack",
    );
    assert.equal(backContents(initialInv)?.length, 4, "engineer backpack must start with 4 items");

    const backCtrl = await waitForControl(deps, cdp, /\/equipment\/back\/pick$/, "equipment/back/pick", 12_000);
    await waitForControl(deps, cdp, /\/hand\/0\/pick$/, "hand/0/pick", 5_000);
    await waitForControl(deps, cdp, /\/hand\/1\/pick$/, "hand/1/pick", 5_000);

    // Step 1 (click open): click the worn backpack slot and verify the storage tray lays out all 4 rows.
    await deps.clickAt(cdp, backCtrl.x, backCtrl.y);
    await waitForBoxKey(deps, cdp, /\/storage\/equipment\/back\/$/, "storage/equipment/back/ window");
    for (let i = 0; i < 4; i++) {
      await waitForBoxKey(deps, cdp, new RegExp(`/stored/equipment/back/${i}/take$`), `storage row ${i}`);
    }

    // Step 2 (click row): click row 0 inside the storage tray -> item moves into active hand 0.
    const row0ForClick = await waitForControl(
      deps,
      cdp,
      /\/stored\/equipment\/back\/0\/take$/,
      "stored/equipment/back/0/take",
      10_000,
    );
    const clickSeq = await ledgerCursor(srv.apiOrigin, srv.apiSecret);
    const clickInvCursor = await snapshotSeq(cdp);
    const beforeClickSerial = (await deps.packGeometry(cdp))?.serial ?? null;
    await deps.clickAt(cdp, row0ForClick.x, row0ForClick.y);

    const afterClickState = await waitForState(
      deps,
      srv.apiOrigin,
      srv.apiSecret,
      (st) => {
        const hands = seatedPlayer(st)?.entity?.hands;
        return Array.isArray(hands) && hands[0] !== null && hands[1] === null;
      },
      "hand 0 populated after clicking storage row 0",
    );
    const clickedItemId = seatedPlayer(afterClickState).entity.hands[0];
    const clickLedger = await waitForLedger(
      srv.apiOrigin,
      srv.apiSecret,
      clickSeq,
      (rows) => rows.some((r) => r.event === "item_custody_changed" && r.item_id === clickedItemId && r.to?.holder === playerId),
      `item_custody_changed for clicked item ${clickedItemId}`,
    );
    const clickRow = clickLedger.find((r) => r.event === "item_custody_changed" && r.item_id === clickedItemId && r.to?.holder === playerId);
    const backpackId = clickRow?.from?.holder;
    assert.ok(Number.isInteger(backpackId) && backpackId > 0 && backpackId !== playerId, `missing backpack holder id in ${JSON.stringify(clickRow)}`);
    await waitForSnapshotSince(
      cdp,
      "__inventorySnapshots",
      clickInvCursor,
      (inv) => inv.hands?.[0] !== null && (backContents(inv)?.length ?? -1) === 3,
      "inventory snapshot after storage click (3 remaining in backpack)",
    );
    await waitForBoxGone(deps, cdp, /\/stored\/equipment\/back\/3\/take$/, "storage row 3 after click");

    // Step 3 (drag out): real pointer drag from storage row 0 into empty hand 1.
    const row0ForDrag = await waitForControl(
      deps,
      cdp,
      /\/stored\/equipment\/back\/0\/take$/,
      "stored/equipment/back/0/take after click",
      10_000,
      beforeClickSerial,
    );
    const hand1Ctrl = await waitForControl(deps, cdp, /\/hand\/1\/pick$/, "hand/1/pick", 10_000);
    const dragOutSeq = await ledgerCursor(srv.apiOrigin, srv.apiSecret);
    const dragOutInvCursor = await snapshotSeq(cdp);
    const beforeDragOutSerial = (await deps.packGeometry(cdp))?.serial ?? null;
    await dragBetween(cdp, row0ForDrag, hand1Ctrl);

    const afterDragOutState = await waitForState(
      deps,
      srv.apiOrigin,
      srv.apiSecret,
      (st) => {
        const hands = seatedPlayer(st)?.entity?.hands;
        return Array.isArray(hands) && hands[0] === clickedItemId && hands[1] !== null && hands[1] !== clickedItemId;
      },
      "hand 1 populated after dragging storage row 0 onto hand/1/pick",
    );
    const draggedItemId = seatedPlayer(afterDragOutState).entity.hands[1];
    await waitForLedger(
      srv.apiOrigin,
      srv.apiSecret,
      dragOutSeq,
      (rows) => rows.some((r) => r.event === "item_custody_changed" && r.item_id === draggedItemId && r.to?.holder === playerId),
      `item_custody_changed for dragged item ${draggedItemId}`,
    );
    await waitForSnapshotSince(
      cdp,
      "__inventorySnapshots",
      dragOutInvCursor,
      (inv) => inv.hands?.[1] !== null && (backContents(inv)?.length ?? -1) === 2,
      "inventory snapshot after drag-out (2 remaining in backpack)",
    );
    await waitForBoxGone(deps, cdp, /\/stored\/equipment\/back\/2\/take$/, "storage row 2 after drag-out");

    // Step 4 (drag back in): real pointer drag from hand 0 back onto the worn backpack slot.
    const hand0Ctrl = await waitForControl(
      deps,
      cdp,
      /\/hand\/0\/pick$/,
      "hand/0/pick after drag-out",
      10_000,
      beforeDragOutSerial,
    );
    const backTarget = await waitForControl(deps, cdp, /\/equipment\/back\/pick$/, "equipment/back/pick", 10_000);
    const dragInSeq = await ledgerCursor(srv.apiOrigin, srv.apiSecret);
    const dragInInvCursor = await snapshotSeq(cdp);
    await dragBetween(cdp, hand0Ctrl, backTarget);

    await waitForState(
      deps,
      srv.apiOrigin,
      srv.apiSecret,
      (st) => {
        const hands = seatedPlayer(st)?.entity?.hands;
        return Array.isArray(hands) && hands[0] === null && hands[1] === draggedItemId;
      },
      "hand 0 emptied after dragging item back onto worn backpack",
    );
    await waitForLedger(
      srv.apiOrigin,
      srv.apiSecret,
      dragInSeq,
      (rows) => rows.some((r) => r.event === "item_custody_changed" && r.item_id === clickedItemId
        && r.from?.holder === playerId && r.to?.holder === backpackId),
      `item_custody_changed for stowed item ${clickedItemId} returning to backpack ${backpackId}`,
    );
    await waitForSnapshotSince(
      cdp,
      "__inventorySnapshots",
      dragInInvCursor,
      (inv) => inv.hands?.[0] === null && (backContents(inv)?.length ?? -1) === 3,
      "inventory snapshot after drag-in (3 items back in backpack)",
    );
    await waitForBoxKey(deps, cdp, /\/stored\/equipment\/back\/2\/take$/, "storage row 2 restored after drag-in");

    const finalStatus = await waitForStatus(
      srv.apiOrigin,
      (s) => s.phase === "playing",
      "final playing status",
    );
    assert.equal(finalStatus.item_anomalies ?? 0, 0, `unexpected final item_anomalies: ${JSON.stringify(finalStatus)}`);
    assert.equal(finalStatus.ledger_sink_fault ?? null, null, `unexpected final ledger_sink_fault: ${JSON.stringify(finalStatus)}`);
    assertCleanConsole(tab, "storage-live");
  } finally {
    cdp?.close();
    srv.untrack();
    await deps.stopChild(srv.child).catch(() => {});
  }
}

async function main() {
  const scratch = await createLiveScratch("storage-live");
  const chrome = await deps.launchChrome({ profileDir: join(scratch.dir, "chrome") });
  if (!chrome) throw Error("no Chromium binary found (set CHROME)");
  const untrackChrome = scratch.track(() => { try { chrome.process?.kill("SIGTERM"); } catch {} });
  try {
    await withWatchdog("storage-live", 180_000, () => runStorageFlow(chrome, scratch));
    console.log("ok    storage-live (open backpack tray, click row -> hand 0, drag row -> hand 1, drag hand 0 -> backpack)");
  } finally {
    untrackChrome();
    await chrome.stop().catch(() => {});
    await scratch.release();
  }
}

main().catch((err) => {
  console.error(`FAIL  storage-live: ${err.message}`);
  process.exitCode = 1;
});
