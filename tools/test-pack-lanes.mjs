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
  assert.equal((body.match(/\bplaceable_nextest\b/g) ?? []).length, 2);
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

test("committed live browser lanes are listed, scripted, and skip-gated", () => {
  for (const lane of ["lobby-live", "staff-round-live", "storage-live"]) {
    assert(listed.includes(lane), `PACK_LANES includes ${lane}`);
    assert(existsSync(join(packRoot, "tools/live", `${lane}.mjs`)), `tools/live/${lane}.mjs exists`);
  }
  assert.match(
    gate,
    /for lane in lobby-live staff-round-live storage-live;[\s\S]*?live_pair_skip/,
    "live browser lanes run sequentially behind live_pair_skip",
  );
});
