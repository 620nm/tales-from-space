import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";

export function testStationAi({ hud, walkNodes }) {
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
}
