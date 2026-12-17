// Validate shipped UI fixture metadata in Node and lint saved initial trees.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { readFile } from "node:fs/promises";
import { join, resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { parseArgs } from "node:util";

const packRoot = resolve(fileURLToPath(new URL("..", import.meta.url)));
const { values, positionals } = parseArgs({
  options: { "initial-trees": { type: "string" }, audience: { type: "string" } },
  allowPositionals: true,
});
const treeRoot = values["initial-trees"];
if (positionals.length > 1 || (values.audience !== undefined || treeRoot !== undefined) &&
    (!treeRoot || !["ordinary", "staff"].includes(values.audience)))
  throw Error("usage: test-ui-fixtures.mjs [engine] [--initial-trees <directory> --audience ordinary|staff]");
const engineRoot = resolve(positionals[0] ?? process.env.LUNATIC_ENGINE ?? join(packRoot, "..", "lunatic"));
const engineModule = (relative) => import(pathToFileURL(join(engineRoot, relative)).href);
const { addonsFor, loadFixtures } = await engineModule("tools/ui-lab/fixtures.mjs");
// The engine's one pack UI stager reads the declaration (`xtask stage-pack-ui`).
// A nested cargo would rebuild xtask under the outer package's identity.
const cargoEnv = () => Object.fromEntries(Object.entries(process.env).filter(([name]) =>
  !name.startsWith("CARGO_PKG_") && !name.startsWith("CARGO_MANIFEST_")));
const xtaskBin = process.env.LUNATIC_XTASK_BIN;
const declared = xtaskBin
  ? spawnSync(xtaskBin, ["stage-pack-ui", packRoot, "--declaration"],
    { cwd: engineRoot, encoding: "utf8", stdio: ["ignore", "pipe", "inherit"] })
  : spawnSync("cargo", ["run", "-q", "--manifest-path", join(engineRoot, "Cargo.toml"),
    "-p", "xtask", "--", "stage-pack-ui", packRoot, "--declaration"],
  { cwd: engineRoot, encoding: "utf8", stdio: ["ignore", "pipe", "inherit"], env: cargoEnv() });
if (declared.status !== 0)
  throw Error(`xtask stage-pack-ui --declaration failed: ${declared.error?.message ?? `exit ${declared.status}`}`);
const { ui } = JSON.parse(declared.stdout);
if ((ui.entry === undefined) !== (ui.bundle === undefined))
  throw Error("ui.entry and ui.bundle must be declared together");
const hasStaff = ui.staff_entry !== undefined || ui.staff_bundle !== undefined;
if (hasStaff && (ui.staff_entry === undefined || ui.staff_bundle === undefined))
  throw Error("ui.staff_entry and ui.staff_bundle must be declared together");

const fixtures = {
  ordinary: await loadFixtures(packRoot, { audience: "ordinary" }),
  staff: await loadFixtures(packRoot, { audience: "staff" }),
};
const primary = ui.bundle ? await readBundle(ui.bundle) : null;
if (ui.bundle && !primary && !ui.fallback)
  throw Error(`declared UI bundle ${ui.bundle} is not built (fix: xtask build-ui)`);
const staff = ui.staff_bundle ? await readBundle(ui.staff_bundle) : null;
if (ui.staff_bundle && !staff)
  throw Error(`declared staff UI bundle ${ui.staff_bundle} is not built (fix: xtask build-ui)`);
if (staff && !primary)
  throw Error("declared staff UI bundle requires a built ordinary UI bundle");
if (primary) assertPackage(primary, "ordinary", "hud", ui.bundle);
if (staff) assertPackage(staff, "staff", "staff", ui.staff_bundle);

console.log(`Fixture metadata: ${fixtures.ordinary.length} ordinary, ${fixtures.staff.length} staff`);
if (!primary) reportSkip("pack fixture checks: no built pack UI (fix: xtask build-ui)");
if (!hasStaff && fixtures.staff.length > 0)
  reportSkip("pack fixture checks: staff fixtures have no declared staff UI package");

if (treeRoot) {
  const audienceFixtures = fixtures[values.audience];
  const packageBundle = values.audience === "staff" ? staff : primary;
  if (audienceFixtures.length === 0) {
    const root = values.audience === "staff" ? "ui/staff/fixtures" : "ui/fixtures";
    reportSkip(`pack fixture checks: the ${values.audience} package ships no ${root}`);
  } else if (!packageBundle) {
    reportSkip(`pack fixture checks: no built ${values.audience} UI package`);
  } else {
    await lintInitialTrees(treeRoot, values.audience, audienceFixtures, packageBundle);
  }
}

async function lintInitialTrees(root, audience, rows, primaryBundle) {
  const { loadBundle } = await engineModule("pack-ui/tests/bundle.mjs");
  const { lintTree } = await loadBundle("contract/lint.ts");
  const extensions = audience === "ordinary" ? await readBundle("ui/extensions.json") ?? [] : [];
  assert.ok(Array.isArray(extensions), "ui/extensions.json must be an array");
  let packagesChecked = 0;
  for (const fixture of rows) {
    const where = `${audience} fixture ${fixture.name}`;
    const initialPath = join(root, "_initial", `${fixture.name}.tree.json`);
    const initial = JSON.parse(await readFile(initialPath, "utf8"));
    assert.ok(isRecord(initial), `${where}: initial package trees map package ids to trees`);

    const expected = [primaryBundle];
    if (audience === "ordinary") {
      for (const extension of addonsFor(primaryBundle, extensions, fixture.view)) {
        const bundle = await readBundle(extension.bundle);
        assert.ok(bundle, `${where}: addon ${extension.bundle} is built`);
        assertPackage(bundle, "ordinary", extension.slot, extension.bundle);
        expected.push(bundle);
      }
    }

    for (const bundle of expected) {
      const packageId = bundle.id;
      const packageWhere = bundle === primaryBundle ? `${where}, primary ${packageId}` : `${where}, addon ${bundle.slot} (${packageId})`;
      assert.ok(Object.hasOwn(initial, packageId), `${packageWhere}: initial tree artifact has this package id`);
      const tree = initial[packageId];
      if (bundle === primaryBundle)
        assert.ok(nonEmptyTree(tree), `${packageWhere}: the initial main tree is nonempty`);
      else assert.ok(tree === null || Array.isArray(tree) || isRecord(tree), `${packageWhere}: the initial addon tree is a tree or null`);
      assertUniqueIds(tree, packageWhere);
      assertLintClean(lintTree, tree, bundle, packageWhere);
      packagesChecked++;
    }
  }
  console.log(`Initial layout checks: ${packagesChecked} package trees across ${rows.length} ${audience} fixtures`);
}

async function readBundle(relative) {
  try {
    return JSON.parse(await readFile(join(packRoot, relative), "utf8"));
  } catch (error) {
    if (error.code !== "ENOENT") throw error;
    return null;
  }
}

function assertUniqueIds(tree, where) {
  const ids = new Set();
  const visit = (node) => {
    if (Array.isArray(node)) return node.forEach(visit);
    if (!node || typeof node !== "object") return;
    if (typeof node.id === "string") {
      assert.ok(!ids.has(node.id), `${where}: id ${node.id} is not repeated`);
      ids.add(node.id);
    }
    for (const child of node.children ?? []) visit(child);
  };
  visit(tree);
}

function assertLintClean(lintTree, tree, bundle, where) {
  const findings = lintTree(tree, bundle.styles ?? [], bundle.fonts ?? [])
    .map((finding) => `${finding.rule} ${finding.node ?? finding.class ?? ""}: ${finding.message}`);
  assert.deepEqual(findings, [], `${where}: the layout lint is clean`);
}

function reportSkip(reason) {
  console.log(`SKIP ${reason}`);
}

function assertPackage(bundle, audience, slot, path) {
  assert.ok(isRecord(bundle), `declared UI bundle ${path} is a package object`);
  assert.ok(typeof bundle.id === "string" && bundle.id.length > 0, `declared UI bundle ${path} has a package id`);
  assert.equal(bundle.audience ?? "ordinary", audience, `declared UI bundle ${path} uses the ${audience} audience`);
  assert.equal(bundle.slot, slot, `declared UI bundle ${path} uses the ${slot} slot`);
}

function nonEmptyTree(tree) {
  const roots = Array.isArray(tree) ? tree : [tree];
  return roots.length > 0 && roots.every((node) => isRecord(node) && typeof node.id === "string" && node.id.length > 0);
}

function isRecord(value) {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}
