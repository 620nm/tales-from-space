#!/usr/bin/env node
// The pack's node tests, in one run: the lints over ui/ and content/,
// then every test-*.mjs under tools/ (feature subdirectories included)
// against the engine checkout's SDK. The
// engine is the first argument or LUNATIC_ENGINE, else the checkout
// beside this one; the engine's gate runs this as its `pack-node` lane.
//
//   node tools/test.mjs [/abs/path/to/lunatic]
//   node --import ./tools/node/sdk-preamble.mjs tools/test-document-labels.mjs /abs/path/to/lunatic
import { spawnSync } from "node:child_process";
import { readdirSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const TOOLS = join(ROOT, "tools");
const engine = resolve(process.argv[2] ?? process.env.LUNATIC_ENGINE ?? join(ROOT, "..", "lunatic"));
const preamble = new URL("./node/sdk-preamble.mjs", import.meta.url).href;
// Pure data, art, Luau and gate tests that never import `ui/` or `@lunatic/ui`.
const plainNodeTests = new Set([
  "test-live-harness",
  "test-bake-art",
  "test-editor-atmos",
  "test-editor-previews",
  "test-editor-sections",
  "test-engine-revision",
  "test-map-fixtures",
  "test-pack-lanes",
  "test-profile",
  "test-residue-tiers",
  "test-roster-facts",
  "test-subfloor-layers",
  "test-ui-fixtures",
  "test-weapons-dirt-art",
]);

const testFiles = [TOOLS, join(TOOLS, "staff"), join(TOOLS, "station-ai")]
  .flatMap((dir) => readdirSync(dir)
    .filter((name) => /^test-.*\.mjs$/.test(name))
    .map((name) => [name.replace(/\.mjs$/, ""), join(dir, name)]))
  .sort(([a], [b]) => a.localeCompare(b));

const steps = [
  ["theme-lint", [join(TOOLS, "theme-lint.mjs")]],
  ["keyed-messages", [join(TOOLS, "keyed-messages.mjs"), "--check"]],
  ...testFiles.map(([name, path]) => [
    name,
    plainNodeTests.has(name) ? [path, engine] : ["--import", preamble, path, engine],
  ]),
];

let failed = 0;
for (const [name, args] of steps) {
  const run = spawnSync(process.execPath, args, {
    cwd: ROOT, encoding: "utf8", env: { ...process.env, LUNATIC_ENGINE: engine },
  });
  const ok = run.status === 0;
  const skips = (run.stdout ?? "").split("\n").filter((line) => line.startsWith("SKIP "));
  console.log(`${ok ? skips.length ? "skip" : "ok  " : "FAIL"}  ${name}`);
  if (ok) for (const skip of skips) console.log(skip);
  if (!ok) {
    failed++;
    process.stdout.write(run.stdout ?? "");
    process.stderr.write(run.stderr ?? "");
  }
}
if (failed) {
  console.error(`${failed} of ${steps.length} pack node steps failed`);
  process.exit(1);
}
