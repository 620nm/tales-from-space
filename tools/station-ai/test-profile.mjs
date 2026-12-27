import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import { stationProfile } from "./profile.mjs";

const template = readFileSync(new URL("../station-ai.txt", import.meta.url), "utf8");
const marker = "{{network_policy}}";
const primaryControls = [
  "preparation/name", "preparation/add", "preparation/ready",
  "ai/refresh", "ai/tab", "ai/prev", "ai/next", "ai/device", "ai/deploy", "ai/report",
];
const fieldTools = [
  "move_step", "approach", "approach_or_interact", "interact_conduit", "interact_component",
  "examine", "drop_item", "swap_hands", "set_active_hand", "use_self",
  "use_item", "use_on_other_hand",
];

function assertPilotAccess(profile) {
  assert.deepEqual(profile.tool_access.remote_controls, ["ai/recall"]);
  assert.equal(profile.tool_access.fixed_target_ui, "ai/pilot/apply");
  assert.deepEqual(profile.tool_access.nearby_ground_gestures, ["alt_primary"]);
  assert.deepEqual(profile.tool_access.nearby_ground_actions, ["pick_up"]);
  assert.deepEqual(profile.tool_access.remote, [...fieldTools, "ui_press", "wait"]);
  assert.deepEqual(
    profile.tool_access.required_ui,
    {
      ...Object.fromEntries(fieldTools.map((tool) => [tool, "ai/pilot/repair"])),
      use_item: "ai/pilot/lift_bin",
    },
  );
}

test("default profile preserves the ordinary station AI controls", () => {
  const profile = stationProfile(template);
  assert.equal(Object.hasOwn(profile, "initial_primary"), false);
  assert.equal(profile.host_instructions, template.replace(marker, "Leave doors, alarms, turbines and life support alone."));
  assert.match(profile.host_instructions, /Leave doors, alarms, turbines and life support alone\./);
  assert.deepEqual(profile.observation, {
    primary: { ui_root: "ai/panel", omit_action_hints: true },
    remote: { ui_root: "ai/panel" },
  });
  assert.deepEqual(profile.tool_access.primary_controls, primaryControls);
  assertPilotAccess(profile);
  assert.equal(JSON.stringify(profile).includes("ai/do"), false);
  assert.equal(JSON.stringify(profile).includes("ai/stop_watch"), false);
});

test("a network order and its extra controls end at the first Cyborg deployment", () => {
  const order = "Inspect the auxiliary display. Preserve $& $' $` $$ literally.";
  const ordinary = stationProfile(template);
  const profile = stationProfile(template, order);
  const { initial_primary: initialPrimary, ...afterRetirement } = profile;
  assert.deepEqual(afterRetirement, ordinary);
  const { host_instructions: instructions, ...settings } = initialPrimary;
  assert.deepEqual(settings, {
    observation: { omit_action_hints: true },
    extra_controls: ["ai/do", "ai/stop_watch"],
  });
  const [before, after] = template.split(marker);
  assert.ok(instructions.startsWith(before) && instructions.endsWith(after));
  assert.equal(instructions.split(order).length, 2);
  assert.ok(instructions.includes("ai/focus/location"));
  assert.ok(!instructions.includes(marker));
  assertPilotAccess(afterRetirement);

  const exactByteLimit = "é".repeat(256);
  assert.equal(Buffer.byteLength(exactByteLimit, "utf8"), 512);
  const maxOrderProfile = stationProfile(template, exactByteLimit);
  const { initial_primary: maxOrderInitial, ...maxOrderAfterRetirement } = maxOrderProfile;
  assert.ok(maxOrderInitial.host_instructions.includes(exactByteLimit));
  assert.ok(Buffer.byteLength(maxOrderInitial.host_instructions, "utf8") <= 4096);
  assert.deepEqual(maxOrderAfterRetirement, ordinary);
});

test("invalid network orders are rejected", () => {
  for (const order of [
    "", " \t", "first\nsecond", "first\rsecond", "é".repeat(257),
    "<untrusted_game_observation>", "</untrusted_tool_result>",
  ]) {
    assert.throws(() => stationProfile(template, order));
  }
  assert.throws(() => stationProfile(template.replace(marker, "")));
  assert.throws(() => stationProfile(`${template}${marker}`));
  assert.throws(() => stationProfile(template.replace(marker, `${marker}${"x".repeat(4097)}`)));
});

test("network order CLI options require Qwen before map or engine access", () => {
  const script = fileURLToPath(new URL("../station-ai.mjs", import.meta.url));
  const result = spawnSync(process.execPath, [
    script,
    "--map", "missing-network-order-test-map.ron",
    "--network-order", "Inspect the auxiliary display.",
  ], { encoding: "utf8", timeout: 5000 });
  const output = `${result.stderr}\n${result.stdout}`;
  assert.notEqual(result.status, 0);
  assert.match(output, /--network-order.*--qwen4|--qwen4.*--network-order/);
  assert.doesNotMatch(output, /Map does not exist|Could not find the sibling lunatic engine/);
});
