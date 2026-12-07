#!/usr/bin/env node
// Compare GPUI gameplay pixels with the selected backdrop's baked atlas cells.
import assert from "node:assert/strict";
import { mkdir, mkdtemp, readFile, writeFile } from "node:fs/promises";
import { join, resolve } from "node:path";
import { pathToFileURL } from "node:url";
import { parseArgs } from "node:util";

const PACK = resolve(import.meta.dirname, "..");
const MAP = join(PACK, "tests/fixtures/backdrop.ron");
const BACKENDS = {
  webgl2: ["--disable-webgpu", "--enable-unsafe-swiftshader"],
  webgpu: ["--enable-unsafe-webgpu", "--use-angle=swiftshader", "--use-vulkan=swiftshader",
    "--enable-features=Vulkan", "--enable-unsafe-swiftshader"],
};
const SPAWN = { x: 3, y: 2, level: 1 };
const EYE = { x: SPAWN.x + 0.5, y: SPAWN.y + 0.5 };
// The first lower band in content/capabilities.luau.
const BAND = { scale: 0.965, tint: 0.9, offset: { x: 0, y: 0 } };
const PROBES = [
  { label: "eye-level space", x: 2, y: 2 },
  { label: "lower space through an aperture", x: 4, y: 3, lower: true },
  { label: "rock-floor substrate", x: 6, y: 2, sprite: "rock_floor" },
  { label: "opaque floor over space", x: 4, y: 2, sprite: "floor" },
];

const CONTEXT_TRACE = `(() => {
  const kinds = new WeakMap();
  const getContext = HTMLCanvasElement.prototype.getContext;
  HTMLCanvasElement.prototype.getContext = function (kind, ...args) {
    const context = getContext.call(this, kind, ...args);
    if (context) kinds.set(this, kind);
    return context;
  };
  globalThis.__gameplayCanvasBackend = () => kinds.get(document.querySelector("canvas")) ?? null;
})()`;

async function backdropTable(web) {
  const atlas = await readFile(join(web, "assets/atlas.ron"), "utf8");
  const row = atlas.match(/\bname:\s*"space_backdrop"[\s\S]*?\bsize:\s*\((\d+),\s*(\d+)\)[\s\S]*?\bsprites:\s*\[([^\]]*)\]/);
  assert.ok(row, "the baked atlas declares space_backdrop");
  const cols = Number(row[1]), rows = Number(row[2]);
  const cells = Array.from(row[3].matchAll(/"([^"]+)"/g), (match) => match[1]);
  assert.ok(cols > 0 && rows > 0 && cells.length === cols * rows, "the backdrop has a complete cell table");
  return (x, y) => cells[(y % rows) * cols + x % cols];
}

const LINEAR = Array.from({ length: 256 }, (_, byte) => {
  const c = byte / 255;
  return c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4;
});
const srgb = (c) => 255 * (c <= 0.0031308 ? c * 12.92 : 1.055 * c ** (1 / 2.4) - 0.055);
const rounded = (v) => Number(v.toFixed(3));

// The fixture fits at 1x source zoom. The tile pass snaps its quad origin to
// the raster and reads a nearest texel at each screenshot pixel center.
function tileSamples(image, corner, span, tile) {
  const left = Math.round(corner.x), top = Math.round(corner.y);
  assert.ok(left >= 0 && top >= 0 && left + span <= image.width && top + span <= image.height,
    "probe is fully inside the gameplay viewport");
  const samples = [];
  for (let y = Math.ceil(span / 8); y < 7 * span / 8; y++) {
    const v = (y + 0.5) * tile / span;
    if (Math.abs(v - Math.round(v)) < 0.025) continue;
    for (let x = Math.ceil(span / 8); x < 7 * span / 8; x++) {
      const u = (x + 0.5) * tile / span;
      if (Math.abs(u - Math.round(u)) < 0.025) continue;
      const px = left + x, py = top + y;
      const at = 4 * (py * image.width + px);
      const cell = 4 * (Math.floor(v) * tile + Math.floor(u));
      samples.push({ at: [px, py], cell, rgb: image.rgba.subarray(at, at + 3) });
    }
  }
  assert.ok(samples.length >= 350, `only ${samples.length} interior probe pixels`);
  return samples;
}

// Fit one neutral linear gain to the patch for its ambient light and band
// tint. The residual still compares the spatial color of every sampled texel.
function pictureMatch(samples, art) {
  let dot = 0, energy = 0;
  for (const { cell, rgb } of samples) {
    for (let c = 0; c < 3; c++) {
      const source = LINEAR[art.rgba[cell + c]];
      dot += source * LINEAR[rgb[c]];
      energy += source * source;
    }
  }
  const gain = energy ? dot / energy : 0;
  let error = 0, peak = null, peakByte = -1;
  for (const { at, cell, rgb } of samples) {
    const baked = art.rgba.slice(cell, cell + 3);
    const predicted = baked.map((c) => srgb(LINEAR[c] * gain));
    for (let c = 0; c < 3; c++) error += (rgb[c] - predicted[c]) ** 2;
    const bright = Math.max(...baked);
    if (bright > peakByte) {
      peakByte = bright;
      peak = { at, baked, painted: Array.from(rgb), predicted: predicted.map(Math.round) };
    }
  }
  return { gain: rounded(gain), rms: rounded(Math.sqrt(error / (3 * samples.length))), peak };
}

async function play(cdp, output, backend, web, backdrop, kit, { apiOrigin, secret }, helpers) {
  const evidence = { requested: backend, probes: [] };
  try {
    await kit.park();
    await cdp.evaluate("new Promise(done => requestAnimationFrame(() => requestAnimationFrame(done)))");
    const { drawn, camera } = await cdp.evaluate(`({
      drawn: globalThis.__gameplayCanvasBackend(), camera: globalThis.__camera()
    })`);
    evidence.drawn = drawn;
    evidence.camera = camera;
    assert.equal(drawn, backend, "gameplay canvas backend");
    assert.equal(camera.dpr, 1, "physical samples require DPR 1");
    const [worldX, worldY] = helpers.GUI_SCENE_ORIGIN;
    const state = await helpers.fetchState(apiOrigin, secret);
    const seated = state.sessions[0]?.entity;
    const pawn = state.entities.find((entity) => entity.entity === seated);
    evidence.pawn = pawn ? { ...pawn.at, level: pawn.level } : null;
    assert.deepEqual(evidence.pawn, {
      x: worldX + SPAWN.x, y: worldY + SPAWN.y, level: SPAWN.level,
    }, "joined pawn stays at the authored upper-deck spawn");
    assert.ok(Math.abs(camera.cx - (worldX + EYE.x)) < 0.05
      && Math.abs(camera.cy - (worldY + EYE.y)) < 0.05, "camera follows the upper-deck spawn");
    const png = await cdp.screenshot();
    await writeFile(join(output, "backdrop.png"), png);
    const image = helpers.decode(png);
    const cells = new Map();
    const failures = [];
    for (const probe of PROBES) {
      const { label, x, y, lower, sprite } = probe;
      const expected = sprite ?? backdrop(x, y);
      const alternatives = sprite ? [backdrop(x, y)] : ["space", backdrop(x + worldX, y + worldY)];
      assert.ok(!alternatives.includes(expected), `${label} needs a distinct atlas control`);
      for (const name of [expected, ...alternatives]) {
        if (!cells.has(name)) cells.set(name, await helpers.atlasCell(cdp, web, name));
      }
      const art = cells.get(expected);
      const corner = await kit.css(lower ? helpers.levelForward(BAND, EYE, probe, 1) : probe);
      const samples = tileSamples(image, corner, camera.ppt * (lower ? BAND.scale : 1), art.tile);
      const match = pictureMatch(samples, art);
      const rivals = alternatives.map((name) => ({ name, ...pictureMatch(samples, cells.get(name)) }));
      const light = rounded(match.gain / (lower ? BAND.tint : 1));
      evidence.probes.push({ label, expected, light, pixels: samples.length, match, rivals });
      if (light < 0.045 || light > 0.28 || match.rms > 2.5
          || rivals.some((rival) => rival.rms < match.rms + 1)) {
        failures.push(label);
      }
    }
    assert.deepEqual(failures, [], "tile patches must match the shaded map-local atlas art");
  } finally {
    await writeFile(join(output, "samples.json"), JSON.stringify(evidence, null, 2) + "\n");
  }
}

async function main() {
  const { values } = parseArgs({ options: {
    engine: { type: "string" },
    web: { type: "string" },
    output: { type: "string" },
    backend: { type: "string", default: "both" },
    help: { type: "boolean" },
  } });
  if (values.help) {
    console.log("Usage: node tools/backdrop-live.mjs [--engine PATH] [--web PATH] [--output PATH] [--backend both|webgl2|webgpu]");
    return;
  }
  const backend = values.backend;
  assert.ok(backend === "both" || Object.hasOwn(BACKENDS, backend), `unknown GPU backend ${backend}`);
  const root = resolve(values.engine ?? process.env.LUNATIC_ENGINE ?? join(PACK, "../lunatic"));
  const web = resolve(values.web ?? process.env.LUNATIC_PACK_WEB ?? join(PACK, "target/web"));
  const out = resolve(values.output ?? join(PACK, "target/backdrop-live"));
  const fromEngine = (file) => import(pathToFileURL(join(root, "tools", file)).href);
  const [kit, stage, levels, png, cdpTools, dev, joinTools] = await Promise.all([
    fromEngine("gui-web-scene-kit.mjs"),
    fromEngine("scene-look-stage.mjs"),
    fromEngine("levels-see-down-check.mjs"),
    fromEngine("ui-lab/png.mjs"),
    fromEngine("ui-lab/cdp.mjs"),
    fromEngine("dev/artifacts.mjs"),
    fromEngine("gui-web-join.mjs"),
  ]);
  const { server, gateway } = dev.nativeBinaries(root);
  dev.checkArtifacts(root, [server, gateway], web);
  assert.ok(await cdpTools.findChrome(), "no Chromium found (set CHROME)");
  const backdrop = await backdropTable(web);
  await mkdir(out, { recursive: true });
  const failures = [];
  for (const name of backend === "both" ? Object.keys(BACKENDS) : [backend]) {
    const output = await mkdtemp(join(out, `${name}-`));
    const services = join(output, "services");
    await mkdir(services);
    try {
      await kit.withGuiBrowserSession(`backdrop-${name}`, async (session, expectNoConsoleErrors) => {
        await session.cdp.call("Page.addScriptToEvaluateOnNewDocument", { source: CONTEXT_TRACE });
        await kit.runStagedGui({
          session, root, output: services, staged: PACK, map: MAP, mode: "free_build", web, expectNoConsoleErrors,
          play: (cdp, gameplay) => play(cdp, output, name, web, backdrop, kit.guiProbeKit(cdp, kit.GUI_SCENE_ORIGIN), gameplay, {
            GUI_SCENE_ORIGIN: kit.GUI_SCENE_ORIGIN, decode: png.decode,
            levelForward: levels.levelForward, atlasCell: stage.atlasCell, fetchState: joinTools.fetchState,
          }),
        });
      }, { flags: BACKENDS[name] });
      console.log(`ok    backdrop-live ${name} (${output})`);
    } catch (error) {
      console.error(`backdrop-live ${name}: ${error.stack ?? error.message}\nDiagnostics in ${output}`);
      failures.push(name);
    }
  }
  assert.deepEqual(failures, [], "backdrop-live backends");
}

main().catch((error) => {
  console.error(`backdrop-live: ${error.message}`);
  process.exitCode = 1;
});
