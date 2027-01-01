#!/usr/bin/env node
// Live browser proof for P133 layered, moving backgrounds across WebGL2 and WebGPU.
// Runs five scenarios against delivery.ron (no atlas.ron background definitions) and
// optionally records H.264 MP4 videos + keyframe PNGs to --record-videos.
import assert from "node:assert/strict";
import { rmSync } from "node:fs";
import { mkdir, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { join, resolve } from "node:path";
import { pathToFileURL } from "node:url";
import { parseArgs } from "node:util";
import { loadDeliveryBackdrops } from "./live/backdrop-model.mjs";
import {
  runControlledSpaceScenario,
  runPlanetWindowScenario,
  runShuttleScenario,
  runStationScenario,
  runTitleAndLobbyScenario,
} from "./live/backdrop-scenarios.mjs";

const PACK = resolve(import.meta.dirname, "..");
const BACKENDS = {
  webgl2: ["--disable-webgpu", "--enable-unsafe-swiftshader"],
  webgpu: [
    "--enable-unsafe-webgpu",
    "--use-angle=swiftshader",
    "--use-vulkan=swiftshader",
    "--enable-features=Vulkan",
    "--enable-unsafe-swiftshader",
  ],
};

const SCENARIOS = [
  ["station", runStationScenario],
  ["shuttle", runShuttleScenario],
  ["planet-window", runPlanetWindowScenario],
  ["controlled-space", runControlledSpaceScenario],
  ["title-lobby", runTitleAndLobbyScenario],
];

async function assertAtlasFreeOfBackgrounds(web) {
  const atlas = await readFile(join(web, "assets/atlas.ron"), "utf8");
  assert.ok(!/\bname:\s*"space_backdrop"/.test(atlas), "atlas.ron must not declare space_backdrop");
  assert.ok(!/\bname:\s*"space_gas_backdrop"/.test(atlas), "atlas.ron must not declare space_gas_backdrop");
  assert.ok(!/\bbackgrounds\s*:/.test(atlas), "atlas.ron must not carry a backgrounds table");
}

async function main() {
  const { values } = parseArgs({
    options: {
      engine: { type: "string" },
      web: { type: "string" },
      output: { type: "string" },
      backend: { type: "string", default: "both" },
      "record-videos": { type: "string" },
      only: { type: "string" },
      help: { type: "boolean" },
    },
  });
  if (values.help) {
    console.log("Usage: node tools/backdrop-live.mjs [--engine PATH] [--web PATH] [--output PATH] [--backend both|webgl2|webgpu] [--record-videos DIR] [--only station,shuttle,planet-window,controlled-space,title-lobby]");
    return;
  }
  const backend = values.backend;
  assert.ok(backend === "both" || Object.hasOwn(BACKENDS, backend), `unknown GPU backend ${backend}`);
  const root = resolve(values.engine ?? process.env.LUNATIC_ENGINE ?? join(PACK, "../lunatic"));
  const web = resolve(values.web ?? process.env.LUNATIC_PACK_WEB ?? join(PACK, "target/web"));
  const out = resolve(values.output ?? join(PACK, "target/backdrop-live"));
  const recordDir = values["record-videos"] ? resolve(values["record-videos"]) : null;
  const selectedNames = values.only
    ? values.only.split(",").map((s) => s.trim()).filter(Boolean)
    : SCENARIOS.map(([name]) => name);
  for (const name of selectedNames) {
    assert.ok(SCENARIOS.some(([k]) => k === name), `unknown scenario ${name}`);
  }
  const selected = SCENARIOS.filter(([name]) => selectedNames.includes(name));

  const fromEngine = (file) => import(pathToFileURL(join(root, "tools", file)).href);
  const [kit, stage, levels, png, cdpTools, dev, joinTools] = await Promise.all([
    fromEngine("gui-web-scene-kit.mjs"),
    fromEngine("scene-look-stage.mjs"),
    fromEngine("levels-see-down-check.mjs"),
    fromEngine("ui-lab/png.mjs"),
    fromEngine("ui-lab/cdp.mjs"),
    fromEngine("ui-lab/dev-harness.mjs"),
    fromEngine("gui-web-join.mjs"),
  ]);
  const { server, gateway } = dev.nativeBinaries(root);
  dev.checkArtifacts(root, [server, gateway], web);
  assert.ok(await cdpTools.findChrome(), "no Chromium found (set CHROME)");

  await assertAtlasFreeOfBackgrounds(web);
  const catalog = await loadDeliveryBackdrops(web, png.decode);
  assert.ok(catalog.backgrounds.has("space_backdrop"), "delivery.ron must declare space_backdrop");
  assert.ok(catalog.backgrounds.has("space_gas_backdrop"), "delivery.ron must declare space_gas_backdrop");
  assert.ok(catalog.menuBackground?.name, "delivery.ron must pin menu_background");
  assert.ok(catalog.bgShas.size >= 4, `expected >= 4 deduplicated background images, got ${catalog.bgShas.size}`);

  await mkdir(out, { recursive: true });
  if (recordDir) {
    await mkdir(join(recordDir, "frames"), { recursive: true });
  }
  const helpers = {
    backends: BACKENDS,
    GUI_SCENE_ORIGIN: kit.GUI_SCENE_ORIGIN,
    OPEN_LINE: joinTools.OPEN_LINE,
    API_LINE: joinTools.API_LINE,
    decode: png.decode,
    levelForward: levels.levelForward,
    atlasCell: stage.atlasCell,
    fetchState: joinTools.fetchState,
    joinFromTitle: joinTools.joinFromTitle,
    stopChild: joinTools.stopChild,
    waitForLaidControl: joinTools.waitForLaidControl,
    packGeometry: joinTools.packGeometry,
    clickAt: joinTools.clickAt,
    tapKey: joinTools.tapKey,
  };

  const activeScratch = new Set();
  const cleanupScratch = () => {
    for (const dir of activeScratch) {
      try { rmSync(dir, { recursive: true, force: true }); } catch {}
    }
    activeScratch.clear();
  };
  for (const sig of ["SIGINT", "SIGTERM"]) {
    process.once(sig, () => {
      cleanupScratch();
      process.exit(sig === "SIGINT" ? 130 : 143);
    });
  }
  const backendList = backend === "both" ? Object.keys(BACKENDS) : [backend];
  const report = {
    menuBackground: catalog.menuBackground,
    backgroundCount: catalog.backgrounds.size,
    backgroundImages: catalog.bgShas.size,
    backends: {},
  };
  const failures = [];
  for (let bIdx = 0; bIdx < backendList.length; bIdx++) {
    const name = backendList[bIdx];
    const shouldRecord = recordDir && bIdx === 0 ? recordDir : null;
    const output = await mkdtemp(join(out, `${name}-`));
    const scratchDir = join(output, "scratch");
    await mkdir(scratchDir, { recursive: true });
    activeScratch.add(scratchDir);
    report.backends[name] = {};
    try {
      for (const [scenarioName, fn] of selected) {
        console.log(`run   backdrop-live ${name} / ${scenarioName}${shouldRecord ? " (recording)" : ""}`);
        const res = await fn({
          pack: PACK,
          root,
          web,
          output: join(output, scenarioName),
          backend: name,
          catalog,
          kit,
          helpers,
          recordDir: shouldRecord,
          scratchDir,
        });
        report.backends[name][scenarioName] = res;
        console.log(`ok    backdrop-live ${name} / ${scenarioName}`);
      }
      console.log(`ok    backdrop-live ${name} (${output})`);
    } catch (error) {
      console.error(`FAIL  backdrop-live ${name}: ${error.stack ?? error.message}\nDiagnostics in ${output}`);
      failures.push(name);
    } finally {
      activeScratch.delete(scratchDir);
      if (!failures.includes(name)) {
        await rm(scratchDir, { recursive: true, force: true }).catch(() => {});
      }
    }
  }
  await writeFile(join(out, "report.json"), JSON.stringify(report, null, 2) + "\n");
  assert.deepEqual(failures, [], "backdrop-live backends");
}

main().catch((error) => {
  console.error(`backdrop-live: ${error.message}`);
  process.exitCode = 1;
});
