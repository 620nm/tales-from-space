import assert from "node:assert/strict";

export function checkDesktopHandover({
  hud, documentPrefix, remoteHudScope, walkNodes, makeLaptopDoc, makeFilesDoc,
  makeContactDoc, makeTurbineDoc, makeRefusalModuleDoc,
}) {
  const camA = "android_SWEEP_A";
  const camB = "android_SWEEP_B";
  const prefixA = documentPrefix(remoteHudScope(camA, 1));

  const makeSharedDocs = (tag, { ack2 } = {}) => ({
    "2": makeFilesDoc(2, 1, `${tag}-buf`, `local ${tag} = 1`, ack2 ? 2 : 1, ack2),
    "3": {
      ...makeFilesDoc(3, 1, `${tag}-create`, "local c = 1", 1),
      state: {
        ...makeFilesDoc(3, 1, `${tag}-create`, "local c = 1", 1).state,
        create: { host: ["disl"] },
      },
    },
    "4": makeContactDoc(4, 1, `${tag}-shown`),
    "5": makeContactDoc(5, 1, `${tag}-selected`, { withReadouts: true }),
    "6": makeTurbineDoc(6, 1),
    "7": makeRefusalModuleDoc(7, 1, 7),
  });

  const makeView = ({
    camera = camA,
    remoteActive = true,
    generation = 1,
    laptopOpen = true,
    primaryAck2 = undefined,
    remoteAck2 = undefined,
  } = {}) => ({
    body: true,
    state: {
      identity: { you: 1, name: "Operator" },
      remote: {
        active: remoteActive,
        generation,
        camera,
        body: true,
        state: { identity: { you: 2, name: "android shell" } },
        documents: makeSharedDocs(`remote-${camera}`, { ack2: remoteAck2 }),
        log: [],
      },
    },
    documents: {
      ...(laptopOpen ? { "1": makeLaptopDoc(1, camera) } : {}),
      ...makeSharedDocs("primary", { ack2: primaryAck2 }),
    },
    log: [],
  });

  const populateScope = (tree, view, prefix, editedText) => {
    const all = walkNodes(tree);
    // 1. buffers (dirty draft + guard + pending save continuation)
    const d2 = `${prefix}/2/1`;
    const body2 = all.find((n) => n.id?.startsWith(`${d2}/editor/body/`));
    assert.ok(body2, `body editor mounted for ${d2}`);
    hud.onEvent({ type: "change", id: body2.id, value: editedText, revision: 1 }, view);
    hud.onEvent({ type: "click", id: `${d2}/close`, value: editedText, revision: 1 }, view);
    // 2. createDialogs
    hud.onEvent({ type: "click", id: `${prefix}/3/1/drive/host/create` }, view);
    // 3. shown (switch target drive from host -> media)
    hud.onEvent({ type: "click", id: `${prefix}/4/1/side/target/show/media` }, view);
    // 4. selected (switch workspace page from files -> details)
    hud.onEvent({ type: "click", id: `${prefix}/5/1/workspace/details` }, view);
    // 5. embeddedTab (switch turbine tab from control -> logs)
    hud.onEvent({ type: "click", id: `${prefix}/6/1/tab/logs` }, view);
    // 6. dismissed (dismiss refusal serial 7)
    hud.onEvent({ type: "click", id: `${prefix}/7/1/refusal/ok` }, view);
  };

  const armPendingSave = (view, prefix, editedText) => {
    hud.render(view);
    const resp = hud.onEvent(
      { type: "click", id: `${prefix}/2/1/editor/guard/save`, value: editedText, revision: 1 },
      view,
    );
    const payload = resp.action?.kind === "remote" ? resp.action.action?.payload : resp.action?.payload;
    assert.equal(typeof payload?.request, "string", `pending save receipt for ${prefix}`);
    return payload.request;
  };

  const assertScopeDirty = (tree, prefix, label) => {
    const ids = new Set(walkNodes(tree).map((n) => n.id));
    assert.ok(ids.has(`${prefix}/2/1/editor/guard`), `${label}: buffers guard active`);
    assert.ok(ids.has(`${prefix}/3/1/drive/host/create/dialog`), `${label}: createDialog active`);
    assert.ok(ids.has(`${prefix}/4/1/drive/media`), `${label}: shown drive is media`);
    assert.ok(ids.has(`${prefix}/5/1/details-body`), `${label}: selected page is details`);
    const logsTab = walkNodes(tree).find((n) => n.id === `${prefix}/6/1/tab/logs`);
    assert.ok(logsTab?.class?.includes("workspace-tab-active"), `${label}: embeddedTab is logs`);
    assert.ok(!ids.has(`${prefix}/7/1/refusal`), `${label}: refusal serial 7 dismissed`);
  };

  const assertScopeClean = (tree, prefix, label) => {
    const ids = new Set(walkNodes(tree).map((n) => n.id));
    assert.ok(!ids.has(`${prefix}/2/1/editor/guard`), `${label}: buffers guard cleared`);
    assert.ok(!ids.has(`${prefix}/3/1/drive/host/create/dialog`), `${label}: createDialog cleared`);
    assert.ok(ids.has(`${prefix}/4/1/drive/host`) && !ids.has(`${prefix}/4/1/drive/media`), `${label}: shown drive reset to host`);
    assert.ok(ids.has(`${prefix}/5/1/panes`) && !ids.has(`${prefix}/5/1/details-body`), `${label}: selected page reset to files`);
    const ctrlTab = walkNodes(tree).find((n) => n.id === `${prefix}/6/1/tab/control`);
    const logsTab = walkNodes(tree).find((n) => n.id === `${prefix}/6/1/tab/logs`);
    assert.ok(ctrlTab?.class?.includes("workspace-tab-active"), `${label}: embeddedTab reset to control`);
    assert.ok(!logsTab?.class?.includes("workspace-tab-active"), `${label}: embeddedTab logs inactive`);
    assert.ok(ids.has(`${prefix}/7/1/refusal`), `${label}: refusal dismissal cleared`);
  };

  // Phase 1: populate all 6 maps in both primary and remote camA.
  const viewA = makeView();
  const initialTree = hud.render(viewA);
  populateScope(initialTree, viewA, "doc", "local primary = 2");
  populateScope(initialTree, viewA, prefixA, "local remote = 2");
  const populatedTree = hud.render(viewA);
  assertScopeDirty(populatedTree, "doc", "primary before disconnect");
  assertScopeDirty(populatedTree, prefixA, "remote camA before disconnect");

  // Arm pending save continuation on remote camA, then disconnect via onView ONLY (no render on disconnected view).
  const remoteSaveReq = armPendingSave(viewA, prefixA, "local remote = 2");
  assert.deepEqual(hud.onView(makeView({ remoteActive: false })), { action: undefined });

  // Reconnect to the same camera + (id, gen) with matching save_ack: stale continuation must NOT fire, all 6 remote maps reset, primary intact.
  const reconnectedAcked = makeView({
    remoteAck2: {
      request: remoteSaveReq,
      binding: `remote-${camA}-buf`,
      uid: 7,
      revision: 2,
    },
  });
  assert.deepEqual(hud.onView(reconnectedAcked), { action: undefined }, "swept remote continuation never fires on reconnect");
  const afterDisconnectTree = hud.render(viewA);
  assertScopeClean(afterDisconnectTree, prefixA, "remote camA after disconnect");
  assertScopeDirty(afterDisconnectTree, "doc", "primary preserved across remote disconnect");

  // Phase 2: camera switch camA -> camB -> camA sweeps all 6 camA entries while keeping primary intact.
  populateScope(afterDisconnectTree, viewA, prefixA, "local remote = 3");
  assertScopeDirty(hud.render(viewA), prefixA, "remote camA before camera switch");
  const viewB = makeView({ camera: camB });
  hud.render(viewB);
  const backToATree = hud.render(viewA);
  assertScopeClean(backToATree, prefixA, "remote camA after camera switch to camB");
  assertScopeDirty(backToATree, "doc", "primary preserved across camera switch");

  // Phase 3: laptop close (remote.active still true, laptop doc removed) sweeps remote state on render while preserving primary.
  populateScope(backToATree, viewA, prefixA, "local remote = 4");
  assertScopeDirty(hud.render(viewA), prefixA, "remote camA before laptop close");
  hud.render(makeView({ laptopOpen: false }));
  const afterReopenTree = hud.render(viewA);
  assertScopeClean(afterReopenTree, prefixA, "remote camA after laptop close");
  assertScopeDirty(afterReopenTree, "doc", "primary preserved across laptop close");

  // Replace the controlled target without an intervening inactive view.
  populateScope(afterReopenTree, viewA, prefixA, "local remote = 5");
  const request = armPendingSave(viewA, prefixA, "local remote = 5");
  const replacement = makeView({
    generation: 2,
    remoteAck2: { request, binding: `remote-${camA}-buf`, uid: 7, revision: 2 },
  });
  assert.deepEqual(hud.onView(replacement), { action: undefined }, "old save cannot close a replacement document");
  const replacedTree = hud.render(replacement);
  const replacementPrefix = documentPrefix(remoteHudScope(camA, 2));
  assert.notEqual(replacementPrefix, prefixA);
  const close = (prefix) => hud.onEvent({ type: "click", id: `${prefix}/2/1/close` }, replacement).action;
  assert.equal(close(prefixA), undefined, "old close press cannot follow the replacement");
  assert.deepEqual(close(replacementPrefix), {
    kind: "remote", camera: camA, generation: 2, action: { kind: "close", document: 2, generation: 1 },
  });
  assertScopeClean(replacedTree, replacementPrefix, "same camera, new generation");
  assertScopeDirty(replacedTree, "doc", "primary preserved across replacement");
}
