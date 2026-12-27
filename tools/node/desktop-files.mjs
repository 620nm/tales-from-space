import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";

const laptopFixture = (name) => JSON.parse(readFileSync(
  new URL(`../../ui/fixtures/laptop/${name}.json`, import.meta.url), "utf8",
));

export function testDesktopFiles({ programSlotRows, programResetDialog, filePanes, begin, event, walkNodes }) {
  test("program rows keep slot and source order bound to the current host", () => {
    const source = laptopFixture("laptop-program-stock").view.documents["1"].state;
    const state = {
      ...source,
      stores: [...source.stores, { ...source.stores[0], binding: "later-host" }],
      files: [...source.files,
        { store: "tool_host", binding: "tool", uid: 8, name: "remote", ext: "disl", size: 8 },
        { store: "host", binding: "host-1", uid: 9, name: "notes", ext: "md", size: 8 },
        { store: "host", binding: "source-3", uid: 3, name: "extra", ext: "disl", size: 8 }],
    };
    const doc = { id: 81, generation: 1, title: "Air alarm" }, id = "doc/81/1";
    const toggle = (d, field, option) => ({ kind: "document", document: d.id, generation: d.generation,
      act: "toggle", payload: { field, option } });
    begin();
    const nodes = walkNodes(programSlotRows(id, doc, state, true, true));
    assert.deepEqual(nodes.filter(n => /\/program\/\d+\/id$/.test(n.id)).map(n => n.text), ["alarm", "vents", "horn"]);
    assert.deepEqual(nodes.filter(n => /\/program\/\d+\/load\/\d+$/.test(n.id)).map(n => n.id),
      Array.from({ length: 3 }, (_, slot) => [0, 1, 2].map(file => `${id}/program/${slot}/load/${file}`)).flat());
    assert.deepEqual(nodes.filter(n => n.id?.endsWith("/stock/state")).map(n => n.text), [
      "Stock program", "Altered: not the stock vents.disl", "Empty: stock horn.disl is not running",
    ]);
    assert.deepEqual(event({ type: "click", id: `${id}/program/0/unload` }).action,
      toggle(doc, "program_unload", "alarm:host-1"));
    assert.deepEqual(event({ type: "click", id: `${id}/program/2/load/2` }).action,
      toggle(doc, "program_load", "horn:3:source-3"));
    assert.deepEqual(event({ type: "click", id: `${id}/program/1/compare` }).action,
      toggle(doc, "file_open", "host:2:host-1"));
    event({ type: "click", id: `${id}/program/0/reset` });
    begin();
    programResetDialog(id, doc, state, true);
    assert.deepEqual(event({ type: "click", id: `${id}/programs/reset/confirm` }).action,
      toggle(doc, "program_restore", "alarm:host-1"));

    const nextDoc = { ...doc, generation: 2 }, nextId = "doc/81/2";
    const next = { ...state, stores: state.stores.map(s => s.key === "host" ? { ...s, binding: "host-2" } : s),
      files: state.files.map(f => f.store === "host" ? { ...f, binding: "source-2" } : f) };
    begin();
    const nextNodes = walkNodes(programSlotRows(nextId, nextDoc, next, true, true));
    assert.ok(!nextNodes.some(n => n.id?.startsWith(`${nextId}/program/1/diff`)), "comparison state is generation scoped");
    assert.deepEqual(event({ type: "click", id: `${nextId}/program/1/compare` }).action,
      toggle(nextDoc, "file_open", "host:2:source-2"));
    event({ type: "click", id: `${nextId}/program/0/reset` });
    begin();
    programResetDialog(nextId, nextDoc, next, true);
    assert.deepEqual(event({ type: "click", id: `${nextId}/programs/reset/confirm` }).action,
      toggle(nextDoc, "program_restore", "alarm:host-2"));
  });

  test("desktop app launch stays on host app rows with their sprite and action", () => {
    const source = laptopFixture("laptop-desktop").view.documents["1"].state;
    const doc = { id: 82, generation: 3, title: "laptop" }, id = "doc/82/3";
    const state = { ...source, files: [
      { store: "host", binding: "host-1", uid: 20, name: "guide", ext: "md", size: 4 },
      { store: "host", binding: "host-1", uid: 21, name: "adam", ext: "app", size: 8, fixed: true },
      { store: "media", binding: "media-1", uid: 22, name: "disk", ext: "app", size: 8, fixed: true },
    ] };
    const launch = (uid, generation = doc.generation) => ({ kind: "document", document: doc.id, generation,
      act: "launch_app", payload: { value: String(uid) }, attach: "value" });
    const launcher = { apps: [{ uid: 21, name: "Adam", appId: "adam", sprite: "adam_app" }], launch };
    const render = active => {
      begin();
      const parts = filePanes(id, doc, state, active, [], undefined, launcher);
      return walkNodes({ children: [...parts.toolbar, ...parts.body] });
    };
    const nodes = render(true), byId = key => nodes.find(n => n.id === key);
    assert.ok(byId(`${id}/drive/host/file/0/open`) && byId(`${id}/drive/host/file/1/open`), "host row order");
    assert.equal(byId(`${id}/drive/host/file/0/icon`).asset, "file_md");
    assert.equal(byId(`${id}/drive/host/file/1/icon`).asset, "adam_app");
    assert.equal(byId(`${id}/drive/media/file/0/icon`).asset, "file_disl");
    assert.equal(byId(`${id}/drive/host/file/1/actions`).children[0].id, `${id}/drive/host/file/1/launch`);
    assert.equal(byId(`${id}/drive/host/file/1/launch`).text, "Launch");
    assert.ok(!byId(`${id}/drive/host/file/0/launch`) && !byId(`${id}/drive/media/file/0/launch`));
    assert.deepEqual(event({ type: "click", id: `${id}/drive/host/file/1/launch` }).action, launch(21));
    const inactive = render(false), inactiveById = key => inactive.find(n => n.id === key);
    assert.equal(inactiveById(`${id}/drive/host/file/1/launch`).disabled, true);
    assert.equal(inactiveById(`${id}/app/21/launch`).disabled, true);

    const next = { ...doc, generation: 4 }, nextId = "doc/82/4";
    const replacement = { ...state, files: [{ ...state.files[1], uid: 23, name: "clock" }, state.files[0]] };
    begin();
    const parts = filePanes(nextId, next, replacement, true, [], undefined,
      { apps: launcher.apps, launch: uid => launch(uid, next.generation) });
    const updated = walkNodes({ children: [...parts.toolbar, ...parts.body] });
    assert.equal(updated.find(n => n.id === `${nextId}/drive/host/file/0/icon`).asset, "file_disl");
    assert.ok(!updated.some(n => n.id === `${nextId}/app/21/launch`));
    assert.equal(event({ type: "click", id: `${id}/drive/host/file/1/launch` }).action, undefined);
    assert.deepEqual(event({ type: "click", id: `${nextId}/drive/host/file/0/launch` }).action, launch(23, 4));
  });

  test("contact drives partition the file rows once and keep both panes unchanged", () => {
    const fixtureDoc = laptopFixture("laptop-contact").view.documents["1"];
    const sourceDoc = { ...fixtureDoc, id: 8901, generation: 1 };
    const source = sourceDoc.state;
    const tool = source.script?.data?.tool;
    assert.ok(tool, "contact fixture declares its held tool");
    const targetStore = source.stores.find(store => store.owner === "target" && store.drive === "host");
    const toolStore = source.stores.find(store => store.owner === "tool" && store.drive === "host");
    assert.ok(targetStore && toolStore, "fixture shows both owners' host drives");
    let visits = 0;
    const files = new Proxy(source.files, {
      get(target, key, receiver) {
        if (typeof key === "string" && /^\d+$/.test(key)) visits++;
        return Reflect.get(target, key, receiver);
      },
    });
    const state = { ...source, files };
    const id = `doc/${sourceDoc.id}/${sourceDoc.generation}`;
    begin();
    const parts = filePanes(id, sourceDoc, state, true, [], tool);
    const nodes = walkNodes({ children: [...parts.toolbar, ...parts.body] });
    assert.equal(visits, source.files.length, "both visible drives read each source row once");
    const rowIds = store => nodes
      .filter(node => node.id?.startsWith(`${id}/drive/${store}/file/`) && node.id.endsWith("/open"))
      .map(node => node.id);
    const expectedRowIds = store => source.files
      .filter(file => file.store === store)
      .map((_, index) => `${id}/drive/${store}/file/${index}/open`);
    assert.deepEqual(rowIds(targetStore.key), expectedRowIds(targetStore.key), "target rows keep source order");
    assert.deepEqual(rowIds(toolStore.key), expectedRowIds(toolStore.key), "tool rows keep source order");
    assert.ok(nodes.some(node => node.id === `${id}/drive/${targetStore.key}/file/0/copy-${toolStore.key}`),
      "target copies into the tool store");
    assert.ok(nodes.some(node => node.id === `${id}/drive/${toolStore.key}/file/0/copy-${targetStore.key}`),
      "tool copies into the target store");
    const copy = event({ type: "click", id: `${id}/drive/${targetStore.key}/file/0/copy-${toolStore.key}` }).action;
    assert.equal(copy?.act, "text");
    assert.deepEqual(copy?.payload, {
      field: "file_copy",
      option: `${targetStore.key}:1:${source.files[0].binding}:${toolStore.binding}`,
      text: source.files[0].name,
    });
    const toolCopy = event({ type: "click", id: `${id}/drive/${toolStore.key}/file/0/copy-${targetStore.key}` }).action;
    assert.equal(toolCopy?.act, "text");
    assert.deepEqual(toolCopy?.payload, {
      field: "file_copy",
      option: `${toolStore.key}:1:${source.files[1].binding}:${targetStore.binding}`,
      text: source.files[1].name,
    });

    const toolMediaStore = source.stores.find(store => store.owner === "tool" && store.drive === "media");
    assert.ok(toolMediaStore, "fixture declares the tool's media slot");
    event({ type: "click", id: `${id}/side/tool/show/tool_media` });
    visits = 0;
    begin();
    const selectedParts = filePanes(id, sourceDoc, state, true, [], tool);
    const selectedNodes = walkNodes({ children: [...selectedParts.toolbar, ...selectedParts.body] });
    assert.equal(visits, source.files.length, "selected drives still share one partition");
    assert.deepEqual(selectedNodes
      .filter(node => node.id?.startsWith(`${id}/drive/tool_media/file/`) && node.id.endsWith("/open"))
      .map(node => node.id), [], "the selected empty media drive stays empty");
    assert.ok(selectedNodes.some(node => node.id === `${id}/drive/tool_media/empty`),
      "the selected drive keeps its empty state");

    visits = 0;
    begin();
    const inactiveParts = filePanes(id, sourceDoc, state, false, [], tool);
    const inactive = walkNodes({ children: [...inactiveParts.toolbar, ...inactiveParts.body] });
    assert.equal(visits, source.files.length, "inactive panes still partition once");
    assert.equal(inactive.find(node => node.id === `${id}/drive/${targetStore.key}/file/0/open`).disabled, true);
    assert.equal(inactive.find(node => node.id === `${id}/drive/${targetStore.key}/file/0/copy-${toolMediaStore.key}`).disabled, true);

    const loneState = { ...state, stores: source.stores.filter(store => store.owner === "target") };
    visits = 0;
    begin();
    const lone = filePanes(id, sourceDoc, loneState, true, [], tool);
    assert.equal(visits, source.files.length, "a single visible drive keeps one filter pass");
    assert.ok(!walkNodes({ children: [...lone.toolbar, ...lone.body] })
      .some(node => node.id === `${id}/side/tool`), "an absent tool store stays absent");

    const duplicateState = {
      ...state,
      stores: [...source.stores, { ...targetStore, binding: "duplicate-target-host" }],
    };
    visits = 0;
    begin();
    const duplicateParts = filePanes(id, sourceDoc, duplicateState, true, [], tool);
    const duplicateNodes = walkNodes({ children: [...duplicateParts.toolbar, ...duplicateParts.body] });
    assert.equal(visits, source.files.length, "duplicate store rows share the visible partition");
    assert.deepEqual(duplicateNodes
      .filter(node => node.id?.startsWith(`${id}/drive/${targetStore.key}/file/`) && node.id.endsWith("/open"))
      .map(node => node.id), expectedRowIds(targetStore.key), "the first matching store keeps the same rows");
  });
}
