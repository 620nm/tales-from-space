import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";

function countNumericReads(values) {
  let reads = 0;
  const counted = new Proxy(values, {
    get(target, key, receiver) {
      if (typeof key === "string" && /^(0|[1-9][0-9]*)$/.test(key)) reads += 1;
      return Reflect.get(target, key, receiver);
    },
  });
  return { value: counted, count: () => reads };
}

function countDocumentKeys(documents) {
  let reads = 0;
  const counted = new Proxy(documents, {
    ownKeys(target) {
      reads += 1;
      return Reflect.ownKeys(target);
    },
  });
  return { value: counted, count: () => reads };
}

export function testStationAi({ hud, stationAiPanel, walkNodes }) {
  test("station AI focus partitions operations in one pass and keeps their actions", () => {
    const fixture = JSON.parse(readFileSync(new URL("../../ui/fixtures/hud/station-ai-filter.json", import.meta.url), "utf8"));
    const view = structuredClone(fixture.view);
    const document = view.documents["90"];
    const state = document.state;
    const focus = state.data.focus;
    const reads = countNumericReads(focus.actions);
    focus.actions = reads.value;
    const render = () => walkNodes(stationAiPanel(view, { document, state, data: state.data, active: true }));
    const operations = (nodes) => nodes.filter((node) => node.id.startsWith("ai/do/"));
    const nodes = render();
    assert.equal(reads.count(), focus.actions.length, "focus operations are read once");
    assert.deepEqual(operations(nodes).map((node) => node.id),
      fixture.expect.visible.filter((id) => id.startsWith("ai/do/")));
    for (const [id, expected] of Object.entries(fixture.expect.nodes)) {
      assert.equal(nodes.find((node) => node.id === id)?.text, expected.text, id);
    }
    assert.ok(operations(nodes).every((node) => node.disabled === undefined));

    state.actions = [{ id: "select" }];
    const disabled = operations(render());
    assert.equal(disabled.length, focus.actions.length);
    assert.ok(disabled.every((node) => node.disabled === true));
    focus.actions = [];
    const empty = render();
    assert.equal(operations(empty).length, 0);
    assert.ok(!empty.some((node) => ["ai/focus/operations-title", "ai/focus/service", "ai/focus/filters"].includes(node.id)));

    let currentView = fixture.view;
    for (const step of fixture.steps) {
      if (step.type === "view") {
        currentView = step.view;
        continue;
      }
      hud.render(currentView);
      assert.deepEqual(hud.onEvent({ type: "click", id: step.id }, currentView).action, {
        ...step.expect.actions[0],
        attach: "value",
      });
    }
  });

  test("station AI render shares one primary document list and offered-action index", () => {
    const fixture = JSON.parse(readFileSync(new URL("../../ui/fixtures/hud/station-ai.json", import.meta.url), "utf8"));
    const view = structuredClone(fixture.view);
    const actionReads = countNumericReads(view.documents["90"].state.actions);
    view.documents["90"].state.actions = actionReads.value;
    const documentReads = countDocumentKeys(view.documents);
    view.documents = documentReads.value;

    const nodes = new Map(walkNodes(hud.render(view)).map((node) => [node.id, node]));
    assert.equal(documentReads.count(), 1, "render enumerates the primary map once");
    assert.equal(actionReads.count(), 9, "panel and watch controls share one nine-entry index");
    assert.equal(nodes.get("ai/prev").disabled, true, "disabled pager keeps its short circuit");
    assert.equal(nodes.get("ai/next").disabled, undefined);
    assert.equal(nodes.get("ai/stop_watch").disabled, undefined, "watch control uses the panel index");
  });

  test("station AI offered-action index tolerates incomplete views and stays render-local", () => {
    const fixture = JSON.parse(readFileSync(new URL("../../ui/fixtures/hud/station-ai.json", import.meta.url), "utf8"));
    const render = (view) => new Map(walkNodes(hud.render(view)).map((node) => [node.id, node]));

    for (const actions of [undefined, null, "refresh"]) {
      const view = structuredClone(fixture.view);
      view.documents["90"].state.actions = actions;
      const nodes = render(view);
      assert.equal(nodes.get("ai/refresh").disabled, true);
    }

    const malformed = structuredClone(fixture.view);
    const malformedReads = countNumericReads([null, { id: 7 }, { id: "refresh" }, { id: "refresh" }]);
    malformed.documents["90"].state.actions = malformedReads.value;
    const malformedNodes = render(malformed);
    assert.equal(malformedReads.count(), 4);
    assert.equal(malformedNodes.get("ai/refresh").disabled, undefined);
    assert.equal(malformedNodes.get("ai/toggle").disabled, true);

    const inactive = structuredClone(fixture.view);
    inactive.documents["90"].state.status = 1;
    const inactiveReads = countNumericReads(inactive.documents["90"].state.actions);
    inactive.documents["90"].state.actions = inactiveReads.value;
    const inactiveNodes = render(inactive);
    assert.equal(inactiveReads.count(), 0, "inactive actions do not build the index");
    assert.equal(inactiveNodes.get("ai/recall").disabled, true);
    assert.ok(!inactiveNodes.has("ai/watch-pane"));

    const first = structuredClone(fixture.view);
    const firstReads = countNumericReads([{ id: "refresh" }]);
    first.documents["90"].state.actions = firstReads.value;
    const firstNodes = render(first);
    assert.equal(firstNodes.get("ai/refresh").disabled, undefined);
    assert.equal(firstNodes.get("ai/toggle").disabled, true);

    const second = structuredClone(fixture.view);
    const secondReads = countNumericReads([{ id: "toggle" }]);
    second.documents["90"].state.actions = secondReads.value;
    const secondNodes = render(second);
    assert.equal(secondNodes.get("ai/refresh").disabled, true);
    assert.equal(secondNodes.get("ai/toggle").disabled, undefined);
    assert.equal(firstReads.count(), 1);
    assert.equal(secondReads.count(), 1);
  });

  test("station AI pilot shortcuts require the current rendered view", () => {
    const fixture = JSON.parse(readFileSync(new URL("../../ui/fixtures/hud/station-ai.json", import.meta.url), "utf8"));
    const show = (view) => {
      hud.onView(view);
      return new Map(walkNodes(hud.render(view)).map((node) => [node.id, node]));
    };
    const click = (id, view) => hud.onEvent({ type: "click", id }, view).action;
    const first = show(fixture.view);
    assert.equal(first.get("ai/watch").camera, "station_ai.watch");
    for (const step of fixture.steps.slice(0, 3)) {
      assert.deepEqual(click(step.id, fixture.view), { ...step.expect.actions[0], attach: "value" });
    }

    const next = structuredClone(fixture.view);
    next.documents["90"].generation = 2;
    next.state.remote.generation = 4;
    assert.equal(click("use_self", next), undefined, "handover before render");
    show(next);
    assert.deepEqual(click("ai/recall", next), { ...fixture.steps[1].expect.actions[0], generation: 2, attach: "value" });
    assert.deepEqual(click("use_self", next), {
      kind: "remote", camera: "ai-cyborg", generation: 4, action: { kind: "use_self" },
    });

    const inactive = structuredClone(next);
    inactive.documents["90"].state.status = 1;
    const closed = show(inactive);
    assert.equal(closed.get("ai/recall").disabled, true);
    assert.ok(!closed.has("ai/watch-pane"));
    assert.equal(click("use_self", inactive), undefined, "no local fallback for an inactive pilot");

    delete next.state.remote;
    const withdrawn = show(next);
    assert.ok(withdrawn.has("ai/remote-pending") && withdrawn.has("ai/watch-pane"));
    assert.equal(click("use_self", next), undefined);
    assert.deepEqual(click("ai/recall", next), { ...fixture.steps[1].expect.actions[0], generation: 2, attach: "value" });
    show({ ...next, documents: {} });
  });

  test("reporting a repair rechecks the disclosed row at the click", () => {
    const fixture = JSON.parse(readFileSync(new URL("../../ui/fixtures/hud/station-ai.json", import.meta.url), "utf8"));
    const index = fixture.steps.findIndex((step) => step.id?.startsWith("ai/report/"));
    const { id, expect } = fixture.steps[index];
    const view = fixture.steps[index - 1].view;
    const click = (raw) => hud.onEvent({ type: "click", id }, raw).action;
    hud.onView(view);
    assert.ok(walkNodes(hud.render(view)).some((node) => node.id === id));
    const later = structuredClone(view);
    later.documents["90"].state.data.cleared.report_tick++;
    assert.equal(click(later), undefined);
    assert.equal(click({ ...view, documents: {} }), undefined);
    assert.deepEqual(click(structuredClone(view)), expect.actions[0]);
    assert.equal(click(view), undefined);
  });

  test("station AI research tab renders UnlockTree without nested scroll and dispatches ai_unlock", () => {
    const fixture = JSON.parse(readFileSync(new URL("../../ui/fixtures/hud/station-ai.json", import.meta.url), "utf8"));
    const view = structuredClone(fixture.view);
    const doc = view.documents["90"];
    doc.state.data.tab = "research";
    doc.state.data.devices = [];
    doc.state.data.pages = 1;
    doc.state.data.page = 1;
    delete doc.state.data.focus;
    delete doc.state.data.pilot;
    delete doc.state.data.watching;
    doc.state.actions.push({ id: "ai_unlock", input: 64 });
    doc.unlockFeed = {
      tree: "lunatic/tfs:research.ai",
      ver: 1,
      rev: 1,
      sa: true,
      cur: [
        {
          id: "lunatic/tfs:research.pts.ai",
          l: { k: "lunatic/tfs:research.currency.ai" },
          bal: 60,
        },
      ],
      nodes: [
        {
          id: "ai_core_link",
          v: "full",
          s: "available",
          aff: true,
          x: 0,
          y: 0,
          r: 0,
          mr: 1,
          l: { k: "lunatic/tfs:research.ai.node.ai_core_link.name" },
          d: { k: "lunatic/tfs:research.ai.node.ai_core_link.desc" },
          c: [{ a: 40, c: [0] }],
        },
        {
          id: "ai_diag_bus",
          v: "full",
          s: "locked",
          aff: false,
          x: 1,
          y: 0,
          r: 0,
          mr: 1,
          l: { k: "lunatic/tfs:research.ai.node.ai_diag_bus.name" },
          d: { k: "lunatic/tfs:research.ai.node.ai_diag_bus.desc" },
          req: [{ k: "all", t: [{ n: 0 }] }],
          c: [{ a: 80, c: [0] }],
        },
      ],
    };

    const plainActions = doc.state.actions;
    const actionReads = countNumericReads(plainActions);
    doc.state.actions = actionReads.value;

    const tree = hud.render(view);
    const nodes = new Map(walkNodes(tree).map((node) => [node.id, node]));
    assert.equal(actionReads.count(), 10, "ten-entry action index is enumerated once");
    assert.ok(nodes.has("ai/tab/research"), "research tab renders in tab bar");
    const researchBody = nodes.get("ai/panel/body/research");
    assert.ok(researchBody, "research tab renders height-chained non-scrolling body");
    assert.ok(!researchBody.class?.includes("scroll"), "research body does not wrap UnlockTree in a vertical scroll");
    assert.ok(nodes.has("ai/research/tree"), "UnlockTree renders on research tab");
    assert.equal(nodes.get("ai/research/tree/unlock")?.disabled, undefined, "available node unlock button is enabled");

    assert.deepEqual(hud.onEvent({ type: "click", id: "ai/tab/research" }, view).action, {
      kind: "document",
      document: 90,
      generation: 1,
      act: "tab",
      payload: { value: "research" },
      attach: "value",
    });
    assert.deepEqual(hud.onEvent({ type: "activate", id: "ai/research/tree/unlock" }, view).action, {
      kind: "document",
      document: 90,
      generation: 1,
      act: "ai_unlock",
      payload: { value: "ai_core_link" },
      attach: "value",
    });

    doc.state.actions = plainActions;
    const withoutOffer = structuredClone(view);
    withoutOffer.documents["90"].state.actions = withoutOffer.documents["90"].state.actions
      .filter((entry) => entry.id !== "ai_unlock");
    const disabledNodes = new Map(walkNodes(hud.render(withoutOffer)).map((node) => [node.id, node]));
    assert.equal(disabledNodes.get("ai/research/tree/unlock")?.disabled, true);
    assert.equal(hud.onEvent({ type: "activate", id: "ai/research/tree/unlock" }, withoutOffer).action, undefined);

    const noFeed = structuredClone(view);
    delete noFeed.documents["90"].unlockFeed;
    const emptyNodes = new Map(walkNodes(hud.render(noFeed)).map((node) => [node.id, node]));
    assert.ok(emptyNodes.has("ai/research/empty"));
    assert.ok(!emptyNodes.has("ai/research/tree"));
  });

  test("research console RD AI-inspector mode hides queue, disables unlock, and handles absent balances", () => {
    const baseView = (dataPatch, unlockFeed) => ({
      version: 5,
      revision: 1,
      body: true,
      state: { identity: { you: 5, name: "Research Director" }, round: { phase: "playing" } },
      documents: {
        "77": {
          id: 77,
          generation: 1,
          title: "Research Console",
          ...(unlockFeed ? { unlockFeed } : {}),
          state: {
            document: "script",
            channel: "research_console",
            status: 2,
            actions: [
              { id: "refresh", input: 4 },
              { id: "unlock", input: 64 },
              { id: "view_mode", input: 32 },
            ],
            data: {
              kind: "research_console",
              powered: true,
              network_online: true,
              connected: true,
              can_unlock: true,
              disk_loaded: true,
              can_manage_queue: true,
              rd_present: true,
              requestable_depts: ["science"],
              queue: [],
              core_mac: "core-01",
              core_name: "Research Core",
              view_mode: "station",
              ai_present: true,
              ai_mac: "ai-core-01",
              ...dataPatch,
            },
          },
        },
      },
      log: [],
    });

    const inspectorFeed = {
      tree: "lunatic/tfs:research.ai",
      ver: 1,
      rev: 2,
      sa: false,
      nodes: [
        {
          id: "ai_core_link",
          v: "full",
          s: "unlocked",
          x: 0,
          y: 0,
          r: 1,
          mr: 1,
          l: { k: "lunatic/tfs:research.ai.node.ai_core_link.name" },
          d: { k: "lunatic/tfs:research.ai.node.ai_core_link.desc" },
        },
        {
          id: "ai_diag_bus",
          v: "full",
          s: "available",
          x: 1,
          y: 0,
          r: 0,
          mr: 1,
          l: { k: "lunatic/tfs:research.ai.node.ai_diag_bus.name" },
        },
      ],
    };

    const stationView = baseView({ view_mode: "station" }, inspectorFeed);
    const stationNodes = new Map(walkNodes(hud.render(stationView)).map((node) => [node.id, node]));
    assert.ok(stationNodes.has("doc/77/1/queue"), "station mode keeps researchQueueSection");
    assert.ok(stationNodes.has("doc/77/1/disk-save"), "station mode preserves disk_save");
    assert.ok(stationNodes.has("doc/77/1/disk-load"), "station mode preserves disk_load");
    assert.equal(stationNodes.get("doc/77/1/view-mode/station")?.disabled, undefined);
    assert.equal(stationNodes.get("doc/77/1/view-mode/ai_inspector")?.disabled, undefined);
    assert.deepEqual(hud.onEvent({ type: "click", id: "doc/77/1/view-mode/ai_inspector" }, stationView).action, {
      kind: "document",
      document: 77,
      generation: 1,
      act: "view_mode",
      payload: { value: "ai_inspector" },
      attach: "value",
    });

    const aiView = baseView({ view_mode: "ai_inspector" }, inspectorFeed);
    const aiNodes = new Map(walkNodes(hud.render(aiView)).map((node) => [node.id, node]));
    assert.ok(aiNodes.has("doc/77/1/ai-inspector-notice"), "inspector mode renders inspector notice");
    assert.ok(!aiNodes.has("doc/77/1/queue"), "inspector mode hides researchQueueSection");
    assert.ok(aiNodes.has("doc/77/1/tree"), "inspector mode renders UnlockTree without feed.cur");
    assert.equal(aiNodes.get("doc/77/1/tree/unlock")?.disabled, true, "inspector mode disables unlock");
    assert.equal(hud.onEvent({ type: "activate", id: "doc/77/1/tree/unlock" }, aiView).action, undefined);
    assert.deepEqual(hud.onEvent({ type: "click", id: "doc/77/1/view-mode/station" }, aiView).action, {
      kind: "document",
      document: 77,
      generation: 1,
      act: "view_mode",
      payload: { value: "station" },
      attach: "value",
    });

    const unavailableView = baseView({ view_mode: "ai_inspector", ai_present: false, ai_mac: null }, inspectorFeed);
    const unavailableNodes = new Map(walkNodes(hud.render(unavailableView)).map((node) => [node.id, node]));
    assert.equal(unavailableNodes.get("doc/77/1/view-mode/ai_inspector")?.disabled, true);
    assert.ok(unavailableNodes.has("doc/77/1/ai-inspector-notice"));
    assert.ok(!unavailableNodes.has("doc/77/1/tree"), "unavailable AI omits inspector tree");

    const nonRdView = baseView({ can_unlock: false, view_mode: "station", ai_present: true }, inspectorFeed);
    const nonRdNodes = new Map(walkNodes(hud.render(nonRdView)).map((node) => [node.id, node]));
    assert.equal(nonRdNodes.get("doc/77/1/view-mode/station")?.disabled, true);
    assert.equal(nonRdNodes.get("doc/77/1/view-mode/ai_inspector")?.disabled, true);
  });
}
