import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { existsSync } from "node:fs";
import { mkdir, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

// PACK_LANES is hand-kept and the selector validates only against
// itself, so a lane named there with no reporting call would select
// green, and a reporting call with no PACK_LANES entry could never
// be selected. Keep the two lists one list.
const checkShPath = process.env.PACK_CHECK_SH ?? fileURLToPath(new URL("./check.sh", import.meta.url));
const packRoot = fileURLToPath(new URL("..", import.meta.url));
const gate = await readFile(checkShPath, "utf8");

const listed = gate.match(/^PACK_LANES="([^"]*)"$/m)?.[1].split(/\s+/).filter(Boolean);
assert(listed, "tools/check.sh declares PACK_LANES");

const reported = new Set();
for (const line of gate.split("\n")) {
  if (/^\s*#/.test(line)) continue;
  const call =
    line.match(/^\s*(?:elif\s+|if\s+)?(?:spawn\s+)?run\s+([a-z][a-z0-9-]*)\s/) ??
    line.match(/\)\s*run\s+([a-z][a-z0-9-]*)\s/) ??
    line.match(/^\s*(?:spawn\s+)?gated\s+"[^"]*"\s+([a-z][a-z0-9-]*)\s/) ??
    line.match(/^\s*(?:blocked|skip|lane_skip)\s+([a-z][a-z0-9-]*)\s/);
  if (call) reported.add(call[1]);
}

test("PACK_LANES names every lane the gate reports, and no other", () => {
  assert.equal(new Set(listed).size, listed.length, "PACK_LANES has no duplicate");
  assert.deepEqual(
    [...reported].sort(),
    [...listed].sort(),
    "the lanes lane_pack reports and the lanes PACK_LANES selects are one set",
  );
});

test("placeable lane delegates selection to LUNATIC_ENGINE tools/gate/placeable.sh", async (t) => {
  assert.match(gate, /^\.\s+"\$ENGINE\/tools\/gate\/placeable\.sh"$/m);
  const body = gate.match(/^placeable_check\(\)\s*\{\n([\s\S]*?)^\}/m)?.[1] ?? "";
  assert.equal((body.match(/\bplaceable_nextest\b/g) ?? []).length, 1);
  assert.doesNotMatch(body, /cargo nextest|--test placeable/);

  const targetDir = join(packRoot, "target");
  await mkdir(targetDir, { recursive: true });
  const scratch = await mkdtemp(join(targetDir, "pack-lanes-placeable-"));
  t.after(() => rm(scratch, { recursive: true, force: true }));
  await mkdir(join(scratch, "tools/gate"), { recursive: true });
  await mkdir(join(scratch, "tools/ui-lab"), { recursive: true });
  for (const rel of [
    "Cargo.toml",
    "tools/check.sh",
    "tools/luau.mjs",
    "tools/lint-units.sh",
    "tools/lint-tree.sh",
    "tools/lint-terms.sh",
    "tools/world-pointer-live.mjs",
    "tools/ui-lab/push-motion-live.mjs",
    "tools/gate/run-log.sh",
  ]) {
    await writeFile(join(scratch, rel), "");
  }
  const run = spawnSync("sh", [checkShPath, "placeable"], {
    cwd: packRoot,
    encoding: "utf8",
    env: { ...process.env, LUNATIC_ENGINE: scratch },
  });
  assert.equal(run.status, 1);
  assert.match(run.stderr, /tools\/gate\/placeable\.sh is missing/);
});

test("browser discovery handles spaces and quotes in the engine path", async (t) => {
  const fn = gate.match(/^browser_skip\(\) \{[\s\S]*?^\}/m)?.[0];
  assert(fn, "tools/check.sh defines browser_skip");
  const target = join(packRoot, "target");
  await mkdir(target, { recursive: true });
  const scratch = await mkdtemp(join(target, "user's checkout "));
  t.after(() => rm(scratch, { recursive: true, force: true }));
  await mkdir(join(scratch, "tools/ui-lab"), { recursive: true });
  await writeFile(join(scratch, "tools/ui-lab/cdp.mjs"), `
    import { existsSync } from "node:fs";
    export const findChrome = async () => existsSync("mod.toml") ? "browser" : null;
  `);
  const run = spawnSync("sh", ["-eu", "-c", `${fn}\nENGINE=$(cd "$1" && pwd)\nbrowser_skip`, "sh", scratch], {
    cwd: packRoot, encoding: "utf8",
  });
  assert.equal(run.status, 0, run.stderr);
  assert.equal(run.stdout, "", run.stderr);
});

test("push-motion requires a GPU and preserves explicit Chrome flags", async (t) => {
  const fn = gate.match(/^push_motion_check\(\) \{[\s\S]*?^\}/m)?.[0];
  assert(fn, "tools/check.sh defines push_motion_check");

  const targetDir = join(packRoot, "target");
  await mkdir(targetDir, { recursive: true });
  const scratch = await mkdtemp(join(targetDir, "pack-lanes-push-motion-"));
  t.after(() => rm(scratch, { recursive: true, force: true }));
  const runner = join(scratch, "tools/ui-lab/push-motion-live.mjs");
  await mkdir(join(scratch, "tools/ui-lab"), { recursive: true });
  await writeFile(runner, "console.log(JSON.stringify([process.env.PUSH_MOTION_REQUIRE_GPU, process.env.CHROME_FLAGS]));\n");
  const env = {
    ...process.env,
    ENGINE: scratch,
    GATE: scratch,
    PACK: packRoot,
    PACK_WEB: join(scratch, "web"),
    PUSH_MOTION_REQUIRE_GPU: "0",
  };

  for (const flags of ["", "--no-sandbox --disable-gpu"]) {
    env.CHROME_FLAGS = flags;
    const run = spawnSync("sh", ["-eu", "-c", `${fn}\npush_motion_check`], {
      cwd: packRoot,
      encoding: "utf8",
      env,
    });
    assert.equal(run.status, 0, run.stderr);
    assert.deepEqual(JSON.parse(run.stdout), ["1", flags]);
  }
});

test("CARRY_PRODUCERS, CARRY_INDEPENDENT and CARRY_BROWSER_GATES are disjoint subsets of PACK_LANES", () => {
  const producers = gate.match(/^CARRY_PRODUCERS="([^"]*)"$/m)?.[1].split(/\s+/).filter(Boolean);
  const independent = gate.match(/^CARRY_INDEPENDENT="([^"]*)"$/m)?.[1].split(/\s+/).filter(Boolean);
  const browser = gate.match(/^CARRY_BROWSER_GATES="([^"]*)"$/m)?.[1].split(/\s+/).filter(Boolean);
  assert(producers?.length, "tools/check.sh declares CARRY_PRODUCERS");
  assert(independent?.length, "tools/check.sh declares CARRY_INDEPENDENT");
  assert(browser?.length, "tools/check.sh declares CARRY_BROWSER_GATES");
  const all = new Set(listed);
  const prodSet = new Set(producers);
  const indSet = new Set(independent);
  for (const lane of producers) assert(all.has(lane), `producer ${lane} is in PACK_LANES`);
  for (const lane of independent) {
    assert(all.has(lane), `independent ${lane} is in PACK_LANES`);
    assert(!prodSet.has(lane), `independent ${lane} is not also a producer`);
  }
  for (const lane of browser) {
    assert(all.has(lane), `browser ${lane} is in PACK_LANES`);
    assert(!prodSet.has(lane), `browser ${lane} is not also a producer`);
    assert(!indSet.has(lane), `browser ${lane} is not also independent`);
  }
  for (const expected of ["world-pointer", "push-motion", "lobby-live", "staff-round-live", "storage-live", "perspectives-live"]) {
    assert(browser.includes(expected), `CARRY_BROWSER_GATES includes ${expected}`);
  }
});

test("specs and ui-fixture-drift overlap post-bake lanes after pack-ui-build and join before ui-shots", () => {
  const uiBuild = gate.indexOf('gated "$BAKE" pack-ui-build pack_ui_build_check');
  const postBakeStart = gate.indexOf('rm -f "$RUN_DIR/roster.done" "$RUN_DIR/roster.ok"');
  const postBakeJoin = gate.indexOf("join_spawned", postBakeStart);
  const uiShots = gate.indexOf("if want ui-shots;", postBakeJoin);
  assert(uiBuild >= 0 && postBakeStart > uiBuild && postBakeJoin > postBakeStart && uiShots > postBakeJoin);
  const group = gate.slice(postBakeStart, postBakeJoin);
  for (const expected of [
    'spawn gated "$BAKE" content ',
    'spawn gated "$BAKE" hints ',
    'spawn gated "$BAKE" maps ',
    'spawn gated "$BAKE" lint-assets ',
    "spawn roster_chain",
    "spawn ui_chain",
    'spawn gated "$UI_BUILT" ui-fixture-drift ui_fixture_drift_check',
    'spawn gated "$BAKE" specs spec_fixture_check',
  ]) {
    assert(group.includes(expected), `post-bake parallel group spawns ${expected.trim()}`);
  }
});

test("initial-tree layout lint runs once per audience in each gate run", async (t) => {
  const targetDir = join(packRoot, "target");
  await mkdir(targetDir, { recursive: true });
  const scratch = await mkdtemp(join(targetDir, "pack-lanes-layout-"));
  t.after(() => rm(scratch, { recursive: true, force: true }));
  await mkdir(join(scratch, "ui/fixtures"), { recursive: true });
  await mkdir(join(scratch, "ui/staff/fixtures"), { recursive: true });

  const lint = gate.match(/^ui_layout_lint_(?:audience|check)\(\) \{[\s\S]*?^\}/gm);
  assert.equal(lint?.length, 2, "extracted both layout lint functions");
  const script = `
${lint.join("\n")}
ui_shot_trees() { mkdir -p "$2"; }
node() {
  [ "$1" = "$PACK/tools/test-ui-fixtures.mjs" ] && [ "$2" = --initial-trees ] &&
    [ -d "$3" ] && [ "$4" = --audience ] || return 1
  printf '%s\\n' "$5"
}
ui_layout_lint_check
echo reuse
ui_layout_lint_check
`;

  for (const name of ["first", "second"]) {
    const runDir = join(scratch, name);
    await mkdir(runDir);
    const run = spawnSync("sh", ["-eu", "-c", script], {
      cwd: scratch,
      encoding: "utf8",
      env: { ...process.env, PACK: scratch, ENGINE: scratch, GATE: scratch, RUN_DIR: runDir },
    });
    assert.equal(run.status, 0, run.stderr);
    assert.equal(run.stdout, "ordinary\nstaff\nreuse\n", `${name} run lints each audience once before reuse`);
  }
});

test("join collects each result once under a run directory with spaces", async (t) => {
  const fns = gate.slice(gate.indexOf("SPAWNED=\n"), gate.indexOf("# spawn_stop --"));
  assert(fns.includes("join_spawned() {"));
  const target = join(packRoot, "target");
  await mkdir(target, { recursive: true });
  const scratch = await mkdtemp(join(target, "gate run "));
  t.after(() => rm(scratch, { recursive: true, force: true }));
  const script = `
${fns}
VERBOSE=0 RUN_DIR=$1 RAN=$1/ran
report() { echo "$1" >> "$RAN"; }
spawn report first
spawn report second
join_spawned
spawn report third
join_spawned
`;
  const run = spawnSync("sh", ["-e", "-c", script, "sh", scratch], { cwd: packRoot, encoding: "utf8" });
  assert.equal(run.status, 0, run.stderr);
  assert.equal(await readFile(join(scratch, "ran"), "utf8"), "first\nsecond\nthird\n");
});

test("spawn_stop escalates TERM-ignoring descendants to KILL before returning", { skip: process.platform !== "linux" }, async (t) => {
  const targetDir = join(packRoot, "target");
  await mkdir(targetDir, { recursive: true });
  const scratch = await mkdtemp(join(targetDir, "pack-lanes-kill-"));
  t.after(() => rm(scratch, { recursive: true, force: true }));
  const pidsFile = join(scratch, "pids");
  const treeFns = gate.slice(gate.indexOf("alive() {"), gate.indexOf("\nread_lock_owner() {"));
  const stopFn = gate.slice(gate.indexOf("spawn_stop() {"), gate.indexOf("\npack_interrupt() {"));
  assert(treeFns.includes("kill_tree_wait() {"), "extracted kill_tree_wait");
  assert(stopFn.includes("kill_tree_wait"), "spawn_stop delegates to kill_tree_wait");
  const script = `
${treeFns}
${stopFn}
RUN_DIR=${JSON.stringify(scratch)}
sh -c 'trap "" TERM; sleep 60 & c=$!; printf "%s %s\\n" "$$" "$c" > "$1.tmp"; mv "$1.tmp" "$1"; wait "$c"' sh ${JSON.stringify(pidsFile)} &
SPAWNED=$!
i=0
while [ ! -f ${JSON.stringify(pidsFile)} ] && [ "$i" -lt 200 ]; do
  sleep 0.05
  i=$((i + 1))
done
spawn_stop
`;
  const started = Date.now();
  const run = spawnSync("sh", ["-c", script], { cwd: packRoot, encoding: "utf8", timeout: 30000 });
  const pids = (await readFile(pidsFile, "utf8")).trim().split(/\s+/).map(Number);
  t.after(() => {
    for (const pid of pids) {
      try {
        process.kill(pid, "SIGKILL");
      } catch {
        /* already dead */
      }
    }
  });
  assert.equal(run.status, 0, run.stderr);
  assert.equal(pids.length, 2, "recorded stubborn child and grandchild");
  assert(Date.now() - started < 25000, "escalated to KILL rather than waiting 60s");
  for (const pid of pids) {
    let alive = true;
    try {
      process.kill(pid, 0);
    } catch {
      alive = false;
    }
    assert.equal(alive, false, `TERM-ignoring pid ${pid} is dead before spawn_stop returns`);
  }
});

test("live browser lanes batch selected checks by host and isolate push-motion", () => {
  const lanes = ["world-pointer", "lobby-live", "staff-round-live", "storage-live", "perspectives-live"];
  for (const lane of [...lanes, "push-motion"]) {
    assert(listed.includes(lane), `PACK_LANES includes ${lane}`);
  }
  for (const lane of ["lobby-live", "staff-round-live", "storage-live", "perspectives-live"]) {
    assert(gate.includes(`${lane}) run ${lane} node "$PACK/tools/live/${lane}.mjs" "$ENGINE" --web "$PACK_WEB"`),
      `${lane} runs against the selected engine and pack bake`);
    assert(existsSync(join(packRoot, "tools/live", `${lane}.mjs`)), `tools/live/${lane}.mjs exists`);
  }
  assert.match(
    gate,
    /LIVE_PAIR_SKIP=\$\(live_pair_skip\)[\s\S]*?for lane in world-pointer lobby-live staff-round-live storage-live perspectives-live;\s*do[\s\S]*?spawn live_lane_run "\$lane"[\s\S]*?done\s*join_spawned\s*stage_stop_if_failed\s*live_lane_run push-motion/,
    "functional live lanes spawn behind live_pair_skip and join before isolated push-motion",
  );

  const schedule = gate.match(/^\s*live_jobs=[\s\S]*?live_lane_run push-motion/m)?.[0];
  assert(schedule, "extracted live lane scheduling block");
  const script = `
uname() { echo "$HOST_NAME"; }
want() { [ "$1" != "\${SKIP_LANE:-}" ]; }
spawn() { printf '%s ' "$2"; }
join_spawned() { echo; }
stage_stop_if_failed() { echo stop; }
live_lane_run() { echo "$1"; }
${schedule}
`;
  for (const [host, jobs, skip, batches] of [
    ["Linux", "", "", [lanes.join(" ")]],
    ["MINGW64_NT-10.0", "", "", lanes],
    ["MSYS_NT-10.0", "", "", lanes],
    ["CYGWIN_NT-10.0", "", "", lanes],
    ["MINGW64_NT-10.0", "2", "", ["world-pointer lobby-live", "staff-round-live storage-live", "perspectives-live"]],
    ["Linux", "2", "lobby-live", ["world-pointer staff-round-live", "storage-live perspectives-live"]],
  ]) {
    const run = spawnSync("sh", ["-eu", "-c", script], {
      cwd: packRoot, encoding: "utf8",
      env: { ...process.env, HOST_NAME: host, GATE_LIVE_JOBS: jobs, SKIP_LANE: skip },
    });
    assert.equal(run.status, 0, run.stderr);
    const lines = run.stdout.split("\n").map((line) => line.trim()).filter(Boolean);
    assert.deepEqual(lines, [...batches, "stop", "push-motion"], `${host} GATE_LIVE_JOBS=${jobs}`);
  }
});

test("ui_shot builds into target/gate/gui, uses --no-png for checks, and pack-node defers layout lint when ui-shots runs", async () => {
  assert.doesNotMatch(gate, /engine_cargo run[\s\S]*?--bin ui_shot/, "ui_shot never runs via cargo run");
  assert.match(gate, /CARGO_TARGET_DIR="\$ENGINE_GUI_TARGET" cargo build[\s\S]*?--bin ui_shot/);
  assert.match(gate, /ENGINE_GUI_TARGET=\$\{ENGINE_GUI_TARGET:-\$ENGINE_TARGET\/gate\/gui\}/);
  assert.match(gate, /ui_shot_takes --no-png && no_png=--no-png/);

  const packNodeFn = gate.match(/^pack_node_check\(\) \{[\s\S]*?^\}/m)?.[0];
  assert(packNodeFn, "tools/check.sh defines pack_node_check");
  for (const [wantShots, expectLint] of [
    ["return 0", ""],
    ["return 1", "lint\n"],
  ]) {
    const script = `
${packNodeFn}
want() { [ "$1" = ui-shots ] && { ${wantShots}; }; return 1; }
node() { :; }
ui_shot_skip() { :; }
ui_layout_lint_check() { echo lint; }
PACK=/tmp ENGINE=/tmp SKIPPED=/dev/null
pack_node_check
`;
    const run = spawnSync("sh", ["-eu", "-c", script], { cwd: packRoot, encoding: "utf8" });
    assert.equal(run.status, 0, run.stderr);
    const lines = run.stdout.split("\n").filter((l) => l === "lint").join("\n");
    assert.equal(lines + (lines ? "\n" : ""), expectLint);
  }
});

test("GATE_LANDING=1 defaults to fail-fast 1 while explicit stages and 0 stay supported", async (t) => {
  assert.match(
    gate,
    /if \[ -z "\$\{GATE_FAIL_FAST:-\}" \]; then\n\s+GATE_FAIL_FAST=1\nfi/,
    "pack gate defaults GATE_FAIL_FAST=1 even under GATE_LANDING=1",
  );
  const fns = gate.slice(
    gate.indexOf("status_line() {"),
    gate.indexOf("\n# skip NAME REASON PHRASE"),
  );
  assert(fns.includes("stage_stop_if_failed() {"), "tools/check.sh defines stage_stop_if_failed");
  const runStart = gate.indexOf("gate_start=$(now_ms)");
  const phase1Join = gate.indexOf("join_spawned", runStart);
  const uiBuiltAt = gate.indexOf("UI_BUILT=$(ui_built_reason)", phase1Join);
  const postBakeJoin = gate.indexOf("join_spawned", uiBuiltAt);
  const uiShots = gate.indexOf("if want ui-shots;", postBakeJoin);
  const liveSkip = gate.indexOf("LIVE_PAIR_SKIP=", uiShots);
  assert(
    gate.indexOf("stage_stop_if_failed", phase1Join) > phase1Join &&
      gate.indexOf("stage_stop_if_failed", phase1Join) < uiBuiltAt,
    "Phase 1 calls stage_stop_if_failed before pack-ui-build",
  );
  assert(
    gate.indexOf("stage_stop_if_failed", uiBuiltAt) > uiBuiltAt &&
      gate.indexOf("stage_stop_if_failed", uiBuiltAt) < postBakeJoin,
    "pack-ui-build calls stage_stop_if_failed before Phase 2",
  );
  assert(
    gate.indexOf("stage_stop_if_failed", postBakeJoin) > postBakeJoin &&
      gate.indexOf("stage_stop_if_failed", postBakeJoin) < uiShots,
    "Phase 2 calls stage_stop_if_failed before ui-shots and live browser lanes",
  );
  assert(
    gate.indexOf("stage_stop_if_failed", uiShots) > uiShots &&
      gate.indexOf("stage_stop_if_failed", uiShots) < liveSkip,
    "ui-shots calls stage_stop_if_failed before live browser lanes",
  );

  // Behavioral check: under `stages`, a failure inside a stage does NOT stop
  // its sibling, then `stage_stop_if_failed` stops the next stage cleanly; under
  // `0`, `stage_stop_if_failed` leaves later stages running.
  const targetDir = join(packRoot, "target");
  await mkdir(targetDir, { recursive: true });
  const scratch = await mkdtemp(join(targetDir, "pack-lanes-stages-"));
  t.after(() => rm(scratch, { recursive: true, force: true }));
  const script = `
${fns}
want() { return 0; }
carry_kept() { return 1; }
carry_green() { :; }
run_log_stamp() { :; }
now_ms() { echo 0; }
took() { echo 0.0s; }
NS=0 VERBOSE=0 STOPS_INFLIGHT=0
RUN_DIR=$SCRATCH RUN_LOG=$SCRATCH/run.log LOGS=$SCRATCH/logs
FAILED=$SCRATCH/failed INCONCLUSIVE=$SCRATCH/inc BLOCKED=$SCRATCH/blocked
OMITTED=$SCRATCH/omitted RAN=$SCRATCH/ran SKIPPED=$SCRATCH/skipped STOP=$SCRATCH/stop
mkdir -p "$LOGS"
: > "$FAILED"; : > "$OMITTED"; : > "$RAN"; : > "$SKIPPED"; : > "$RUN_LOG"
run stage1-a false || true
run stage1-b true || true
stage_stop_if_failed
run stage2-c true || true
`;
  for (const [mode, expectRan, expectOmitted] of [
    ["1", "", "stage1-b\nstage2-c\n"],
    ["stages", "stage1-b\n", "stage2-c\n"],
    ["0", "stage1-b\nstage2-c\n", ""],
  ]) {
    const dir = join(scratch, mode);
    await mkdir(dir);
    const run = spawnSync("sh", ["-c", script], {
      cwd: packRoot,
      encoding: "utf8",
      env: { ...process.env, SCRATCH: dir, GATE_FAIL_FAST: mode },
    });
    assert.equal(run.status, 0, run.stderr);
    assert.equal(await readFile(join(dir, "failed"), "utf8"), "stage1-a\n");
    assert.equal(await readFile(join(dir, "ran"), "utf8"), expectRan);
    assert.equal(await readFile(join(dir, "omitted"), "utf8"), expectOmitted);
  }
});

test("ENGINE_PACKAGES matches engine NATIVE_SELECT when libtest-helper exists and auto-links pack-ui deps", () => {
  assert.match(
    gate,
    /ensure-pack-ui-deps\.sh[\s\S]*?ensure_pack_ui_deps "\$ENGINE"/,
    "auto-links engine pack-ui/node_modules before checking for it",
  );
  assert.match(
    gate,
    /ENGINE_PACKAGES="--workspace --exclude lunatic-gui --features lunatic-ui-guest\/libtest-helper --bin lunatic-server --bin lunatic-gateway --bin xtask"/,
    "aligns engine binary build with engine gate NATIVE_SELECT",
  );
  assert.match(
    gate,
    /seed_spec_order "\$order"/,
    "seeds spec-order.json scheduling hint from primary checkout in fresh worktrees",
  );
});

test("deferred pack-node is pruned from carry unless ui-shots passed or was kept", async (t) => {
  assert.match(gate, /pack_interrupt\(\)[\s\S]*?prune_deferred_carry\s+carry_seal/);
  assert.match(gate, /seal_run_log\(\)[\s\S]*?prune_deferred_carry\s+carry_seal/);

  const pruneFn = gate.match(/^prune_deferred_carry\(\) \{[\s\S]*?^\}/m)?.[0];
  const packNodeFn = gate.match(/^pack_node_check\(\) \{[\s\S]*?^\}/m)?.[0];
  assert(pruneFn && packNodeFn, "extracted prune_deferred_carry and pack_node_check");

  const targetDir = join(packRoot, "target");
  await mkdir(targetDir, { recursive: true });
  const scratch = await mkdtemp(join(targetDir, "pack-lanes-defer-carry-"));
  t.after(() => rm(scratch, { recursive: true, force: true }));

  for (const [name, ran, kept, expectPackNode] of [
    ["ui-shots-unrun", "content\npack-node\n", "", false],
    ["ui-shots-ran", "content\npack-node\nui-shots\n", "", true],
    ["ui-shots-kept", "content\npack-node\n", "ui-shots\n", true],
  ]) {
    const dir = join(scratch, name);
    await mkdir(dir);
    await writeFile(join(dir, "ran"), ran);
    await writeFile(join(dir, "kept"), kept);
    await writeFile(
      join(dir, "green"),
      "green content /logs\ngreen pack-node /logs\nskip pack-node some skip\n",
    );
    const script = `
${packNodeFn}
${pruneFn}
want() { [ "$1" = ui-shots ]; }
node() { :; }
PACK=/tmp ENGINE=/tmp SKIPPED=/dev/null
RUN_DIR=${JSON.stringify(dir)}
RAN=${JSON.stringify(join(dir, "ran"))}
KEPT=${JSON.stringify(join(dir, "kept"))}
CARRY_GREEN=${JSON.stringify(join(dir, "green"))}
pack_node_check
prune_deferred_carry
`;
    const run = spawnSync("sh", ["-eu", "-c", script], { cwd: packRoot, encoding: "utf8" });
    assert.equal(run.status, 0, run.stderr);
    const remaining = await readFile(join(dir, "green"), "utf8");
    assert(remaining.includes("green content /logs"), `${name}: other greens kept`);
    assert.equal(
      remaining.includes("pack-node"),
      expectPackNode,
      `${name}: pack-node carry state matches ui-shots verdict`,
    );
  }
});
