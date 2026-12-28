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
}
