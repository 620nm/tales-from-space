// Five live browser scenarios for P133 layered, moving backgrounds:
// 1) Station in space + multi-level aperture + walk parallax + sunward gas + reduced motion
// 2) Shuttle takeoff drift acceleration, cruise, and landing ease-out to rest
// 3) Planet viewer with moving space watch-camera window
// 4) Controlled body walking in space
// 5) Atlas-free drifting serverless pack title screen + lobby backdrop
import assert from "node:assert/strict";
import { cp, mkdir, readFile, writeFile } from "node:fs/promises";
import { basename, join, resolve } from "node:path";
import {
  VideoRecorder, matchPredicted, parseDeliveryShas, regionColorStats, regionDiff, sampleBackdropLinear, tileSamples,
} from "./backdrop-model.mjs";
import { createLiveScratch, startDev, waitForState } from "./harness.mjs";

const delay = (ms) => new Promise((done) => setTimeout(done, ms));
const BAND = { scale: 0.965, tint: 0.9, offset: { x: 0, y: 0 } };
const KEY_D = { code: "KeyD", key: "d", windowsVirtualKeyCode: 68, nativeVirtualKeyCode: 68 };
const KEY_A = { code: "KeyA", key: "a", windowsVirtualKeyCode: 65, nativeVirtualKeyCode: 65 };
const KEY_MINUS = { code: "Minus", key: "-", windowsVirtualKeyCode: 189, nativeVirtualKeyCode: 189 };

async function secondaryClick(cdp, { x, y }) {
  await cdp.call("Input.dispatchMouseEvent", { type: "mouseMoved", x, y });
  for (const [type, buttons] of [["mousePressed", 2], ["mouseReleased", 0]]) {
    await cdp.call("Input.dispatchMouseEvent", { type, x, y, button: "right", buttons, clickCount: 1 });
  }
}

async function waitFrames(cdp, n = 2) {
  await cdp.evaluate(`new Promise(done => { let i = 0; const step = () => (++i >= ${n} ? done() : requestAnimationFrame(step)); requestAnimationFrame(step); })`);
}

async function holdKeyFrames(cdp, key, ms, recorder, intervalMs = 100) {
  await cdp.call("Input.dispatchKeyEvent", { type: "keyDown", ...key });
  try {
    const end = Date.now() + ms;
    while (Date.now() < end) {
      await delay(intervalMs);
      if (recorder) await recorder.capture(await cdp.screenshot());
    }
  } finally {
    await cdp.call("Input.dispatchKeyEvent", { type: "keyUp", ...key });
  }
}

async function captureSpan(cdp, recorder, ms, intervalMs = 100) {
  const end = Date.now() + ms;
  let last = null;
  while (Date.now() < end) {
    last = await cdp.screenshot();
    await recorder?.capture(last);
    await delay(intervalMs);
  }
  return last ?? await cdp.screenshot();
}

const CONTEXT_TRACE = `(() => {
  const kinds = new WeakMap();
  const orig = HTMLCanvasElement.prototype.getContext;
  HTMLCanvasElement.prototype.getContext = function (kind, ...args) {
    const ctx = orig.call(this, kind, ...args);
    if (ctx) kinds.set(this, kind);
    return ctx;
  };
  globalThis.__gameplayCanvasBackend = () => kinds.get(document.querySelector("canvas")) ?? null;
})()`;

export function contextTraceSource() {
  return CONTEXT_TRACE;
}

/** Clone the pack into scratchDir with optional playtest hook and free_build environment override. */
async function stageProbePack(pack, scratchDir, tag, playtestSource, freeBuildEnv = null) {
  const root = resolve(scratchDir, `pack-${tag}`);
  await mkdir(root, { recursive: true });
  const skip = new Set(["node_modules", "fixtures", "fixture-cases", "fixture-cases.json"]);
  for (const name of [".luaurc", "mod.toml", "modlist.toml", "assets", "content", "locale", "server_locale", "reference", "ui"]) {
    await cp(join(pack, name), join(root, name), {
      recursive: true,
      filter: (p) => name !== "ui" || !skip.has(basename(p)),
    });
  }
  await mkdir(join(root, "maps"), { recursive: true });
  if (playtestSource) {
    await writeFile(join(root, "content/lib/rounds/playtest_entry.luau"), playtestSource);
    const fbFile = join(root, "content/gamemodes/free_build.luau");
    const fbText = await readFile(fbFile, "utf8");
    const stripped = fbText
      .replace('local observe = require("@lib/observation/observe")\n', "")
      .replace("    observe.install(behavior)\n", "");
    await writeFile(fbFile, stripped);
  }
  if (freeBuildEnv) {
    const file = join(root, "content/gamemodes/free_build.luau");
    const text = await readFile(file, "utf8");
    const replaced = text.replace(
      /environment\s*=\s*\{\s*rolls\s*=\s*\{[\s\S]*?\n\s*\},\s*\n\s*\},/,
      `environment = { rolls = { { id = "${freeBuildEnv}", weight = 1 } } },`,
    );
    assert.notEqual(replaced, text, `failed to patch free_build environment to ${freeBuildEnv}`);
    await writeFile(file, replaced);
  }
  return root;
}

function filledRows(w, h, patch) {
  const grid = Array.from({ length: h }, () => Array(w).fill("s"));
  patch(grid);
  return grid.map((r) => `"${r.join("")}"`).join(",\n            ");
}

function vacuumCoords(x0, y0, x1, y1) {
  const out = [];
  for (let y = y0; y <= y1; y++) {
    for (let x = x0; x <= x1; x++) out.push(`(${x},${y},"vacuum")`);
  }
  return out.join(",");
}

const SKY_RECT = { x: 540, y: 270, width: 200, height: 86 };

const STATION_WALK_MAP = `(
    name: "Station walk parallax",
    environment: (kind: Exact(space), gravity_m_s2: Exact(9.80665), background: Exact(Some("space_backdrop"))),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        's': (composition: (substrate: Named("space"))),
        'w': (composition: (components: [(component: "station_base"), (component: "grille"), (component: "reinforced_window_pane")])),
    },
    blends: { "vacuum": (rows: [], temperature_k: 2.7, amount: per_m3) },
    levels: [(
        rows: [
            ${filledRows(35, 21, (g) => {
              for (let x = 6; x <= 28; x++) {
                g[8][x] = "w"; g[9][x] = "."; g[10][x] = "."; g[11][x] = "."; g[12][x] = "w";
              }
            })}
        ],
        structures: [(12, 10, "player_spawn", { "fallback": true })],
        painted: [${vacuumCoords(6, 9, 28, 11)}],
    )],
)`;

const DRIFT_PROBE_MAP = `(
    name: "Shuttle drift probe",
    environment: (kind: Exact(space), background: Exact(Some("space_backdrop"))),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        's': (composition: (substrate: Named("space"))),
        'w': (composition: (components: [(component: "station_base"), (component: "grille"), (component: "reinforced_window_pane")])),
    },
    blends: { "vacuum": (rows: [], temperature_k: 2.7, amount: per_m3) },
    levels: [(
        rows: [
            ${filledRows(29, 21, (g) => {
              for (let x = 11; x <= 17; x++) {
                g[8][x] = "w"; g[9][x] = "."; g[10][x] = "."; g[11][x] = "w";
              }
            })}
        ],
        structures: [(14, 9, "player_spawn", { "fallback": true })],
        painted: [${vacuumCoords(11, 9, 17, 10)}],
    )],
)`;

const SUNWARD_MAP = `(
    name: "Sunward gas sky",
    environment: (kind: Exact(space), background: Exact(Some("space_gas_backdrop"))),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        's': (composition: (substrate: Named("space"))),
    },
    blends: { "vacuum": (rows: [], temperature_k: 2.7, amount: per_m3) },
    levels: [(
        rows: [
            ${filledRows(29, 21, (g) => {
              for (let x = 12; x <= 16; x++) g[10][x] = ".";
            })}
        ],
        structures: [(14, 10, "player_spawn", { "fallback": true })],
        painted: [${vacuumCoords(12, 10, 16, 10)}],
    )],
)`;

const PLANET_VIEWER_MAP = `(
    name: "Planet with space window",
    needs: ["gravity"],
    environment: (kind: Exact(terrestrial), surface_temperature_k: Exact(293.15)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'g': (composition: (substrate: Named("ground"))),
    },
    levels: [(
        rows: [
            ${filledRows(25, 19, (g) => {
              for (let y = 0; y < 19; y++) for (let x = 0; x < 25; x++) g[y][x] = "g";
              for (let y = 8; y <= 10; y++) {
                for (let x = 10; x <= 14; x++) g[y][x] = ".";
              }
            })}
        ],
        structures: [(12, 9, "player_spawn", { "fallback": true })],
    )],
)`;

const CATWALK_W = 35;
const CATWALK_WIRING = [0, 1, 1, 2, 3, 4].map((dx, i) =>
  `(x: ${10 + dx}, y: 10, conduit: "power", channel: "l${i < 2 ? 1 : 2}", kind: "cable", facing: 15),`,
).join("\n            ");

const CONTROLLED_SPACE_MAP = `(
    name: "Controlled body in space",
    environment: (kind: Exact(space), gravity_m_s2: Exact(9.80665), background: Exact(Some("space_backdrop"))),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        's': (composition: (substrate: Named("space"))),
    },
    blends: { "vacuum": (rows: [], temperature_k: 2.7, amount: per_m3) },
    levels: [(
        rows: [
            ${filledRows(CATWALK_W, 21, (g) => {
              for (let x = 6; x <= 28; x++) {
                g[9][x] = "."; g[10][x] = "."; g[11][x] = ".";
              }
            })}
        ],
        structures: [
            (10, 10, "player_spawn", { "fallback": true }),
            (10, 10, "utility_outlet_port"),
            (11, 10, "apn", { "l1_reserve": true, "l2": "input" }),
            (10, 11, "light"),
            (14, 10, "generator"),
        ],
        conduits: [
            ${CATWALK_WIRING}
        ],
        mobs: [(10, 9, "android_shell")],
        items: [(9, 10, "laptop")],
        painted: [${vacuumCoords(6, 9, 28, 11)}],
    )],
)`;

const SPACE_CAM_ROOM_MAP = `(
    name: "Orbit watch room",
    environment: (kind: Exact(space), background: Exact(Some("space_backdrop"))),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        's': (composition: (substrate: Named("space"))),
    },
    blends: { "vacuum": (rows: [], temperature_k: 2.7, amount: per_m3) },
    levels: [(
        rows: [
            ${filledRows(21, 15, (g) => {
              for (let x = 9; x <= 11; x++) g[7][x] = ".";
            })}
        ],
        painted: [${vacuumCoords(9, 7, 11, 7)}],
    )],
)`;

const SHUTTLE_SCRIPT = `
local ui_label = require("@lib/ui_label")
local crew_names = require("@lib/crew/names")
local playtest = {}
local CHANNEL = "p133_shuttle"
local function offer(p: Player, action: string, label: string): ()
    local view: JsonObjectInput = { labels = { [action] = ui_label.pack("lunatic/tfs:" .. label) } }
    local actions = { [action] = 0 }
    if action == "takeoff" then
        assert(not ui.open_participant({ participant = p, channel = CHANNEL, title = sim.msg("lunatic/tfs:observe.title", {}), view = view, actions = actions }))
    else
        assert(not ui.update_participant({ participant = p, channel = CHANNEL, view = view, actions = actions }))
    end
end
function playtest.install(behavior: Definition, default_job: string?): ()
    behavior:handle("round.playtest_assign", { kind = "transform", route = "lifecycle" }, function(ev: RoundPlaytestAssignPayload)
        local job = ev.playtest_role or default_job
        return { assignments = { { participant = ev.participant, name = crew_names.given[1], kit = job, tag = job } } }
    end)
    behavior:handle("participant.join.done", { kind = "react" }, function(ev: ParticipantJoinDonePayload)
        offer(ev.participant, "takeoff", "ui.pipe.open")
    end)
    behavior:handle("ui.action", { kind = "react" }, function(ev: UiActionPayload)
        if ev.channel ~= CHANNEL then return end
        local body = assert(ev.participant.body)
        local tile = assert(body.tile)
        if ev.action == "takeoff" then
            sim.maps.set_drift({ instance = tile.instance, x = -6, y = 0, ease_seconds = 1.5 })
            offer(ev.participant, "land", "ui.staff.move")
        elseif ev.action == "land" then
            sim.maps.set_drift({ instance = tile.instance, x = 0, y = 0, ease_seconds = 1.5 })
            offer(ev.participant, "done", "entity.wrench.name")
        elseif ev.action == "done" then
            assert(not ui.close_participant({ participant = ev.participant, channel = CHANNEL }))
        end
    end)
end
return playtest
`;

const PLANET_CAM_SCRIPT = `
local crew_names = require("@lib/crew/names")
local playtest = {}
local CAM_KEY = "space_window"
local LOGICAL = "lunatic/tfs:p133_space_room"
local pending_player: Player? = nil
function playtest.install(behavior: Definition, default_job: string?): ()
    behavior:handle("round.playtest_assign", { kind = "transform", route = "lifecycle" }, function(ev: RoundPlaytestAssignPayload)
        local job = ev.playtest_role or default_job
        return { assignments = { { participant = ev.participant, name = crew_names.given[1], kit = job, tag = job } } }
    end)
    behavior:handle("participant.join.done", { kind = "react" }, function(ev: ParticipantJoinDonePayload)
        pending_player = ev.participant
        sim.maps.instantiate({
            source = "p133_space_room",
            logical = LOGICAL,
            environment = { profile = "dead_space" },
        })
    end)
    behavior:handle("maps.instantiate.done", { kind = "react" }, function(ev: MapsInstantiateDonePayload)
        if ev.logical ~= LOGICAL then return end
        assert(ev.result == "done", "p133_space_room instantiate failed: " .. tostring(ev.reason))
        local p = pending_player
        if not p then return end
        local center = assert(sim.map_tile(LOGICAL, 10, 7, 0))
        sim.maps.set_drift({ instance = center.instance, x = -4, y = 0, ease_seconds = 0 })
        assert(not sim.camera.open({ participant = p, key = CAM_KEY, lens = "monitor", at = center, label = "Space window" }))
    end)
end
return playtest
`;

function openSpacePatch(image, center, half = 120) {
  return {
    x: Math.max(0, Math.round(center.x - half)),
    y: Math.max(0, Math.round(center.y - half)),
    width: Math.min(image.width, half * 2),
    height: Math.min(image.height, half * 2),
  };
}

/** Scenario 1: station in space, multi-level opening, walk parallax, sunward gas, reduced motion. */
export async function runStationScenario({
  pack, root, web, output, backend, catalog, kit, helpers, recordDir, scratchDir,
}) {
  const recorder = new VideoRecorder(recordDir, "01-station-walk-parallax", scratchDir, 10);
  await recorder.start();
  const report = { backend, probes: [] };
  const mapPath = join(pack, "tests/fixtures/backdrop.ron");
  await mkdir(join(output, "station"), { recursive: true });
  await kit.withGuiBrowserSession(`p133-station-${backend}`, async (session, expectNoConsoleErrors) => {
    await session.cdp.call("Page.addScriptToEvaluateOnNewDocument", { source: contextTraceSource() });
    await kit.runStagedGui({
      session, root, output: join(output, "station"), staged: pack, map: mapPath, mode: "free_build", web, expectNoConsoleErrors,
      play: async (cdp, gameplay) => {
        const probe = kit.guiProbeKit(cdp, helpers.GUI_SCENE_ORIGIN);
        await probe.park();
        await waitFrames(cdp, 3);
        const { drawn, camera } = await cdp.evaluate(`({ drawn: globalThis.__gameplayCanvasBackend(), camera: globalThis.__camera() })`);
        assert.equal(drawn, backend, "gameplay canvas backend");
        assert.equal(camera.dpr, 1);
        const [worldX, worldY] = helpers.GUI_SCENE_ORIGIN;
        const eyeX = 3.5, eyeY = 2.5;
        const png = await cdp.screenshot();
        const image = helpers.decode(png);
        const probes = [
          { label: "eye-level space", x: 2, y: 2, lower: false, sprite: null },
          { label: "lower space through opening", x: 4, y: 3, lower: true, sprite: null },
          { label: "rock_floor substrate", x: 6, y: 2, lower: false, sprite: "rock_floor" },
          { label: "opaque floor over space", x: 4, y: 2, lower: false, sprite: "floor" },
        ];
        const LINEAR = Array.from({ length: 256 }, (_, b) => { const c = b / 255; return c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4; });
        for (const p of probes) {
          const worldTile = p.lower ? helpers.levelForward(BAND, { x: eyeX, y: eyeY }, p, 1) : p;
          const corner = await probe.css(worldTile);
          const span = camera.ppt * (p.lower ? BAND.scale : 1);
          const anchor = { x: camera.cx - worldX, y: camera.cy - worldY };
          const samples = tileSamples(
            image, corner, span, worldTile, p.lower ? BAND.scale : 1,
            p.sprite ? null : { anchorX: anchor.x, anchorY: anchor.y, ppt: camera.ppt },
          );
          if (p.sprite) {
            const art = await helpers.atlasCell(cdp, web, p.sprite);
            const m = matchPredicted(samples, (s) => {
              const u = Math.min(art.tile - 1, Math.floor((s.wx - p.x) * art.tile));
              const v = Math.min(art.tile - 1, Math.floor((s.wy - p.y) * art.tile));
              const i = 4 * (v * art.tile + u);
              return [LINEAR[art.rgba[i]], LINEAR[art.rgba[i + 1]], LINEAR[art.rgba[i + 2]]];
            });
            report.probes.push({ label: p.label, match: m });
            assert.ok(m.rms <= 3.0, `${p.label} rms ${m.rms}`);
          } else {
            const view = { eyeX: anchor.x, eyeY: anchor.y, anchorX: anchor.x, anchorY: anchor.y, driftedX: 0, driftedY: 0, clockS: 0, tilePx: 32, snapScale: camera.ppt / 32, reducedMotion: false };
            const m = matchPredicted(samples, (s) => sampleBackdropLinear(catalog, "space_backdrop", view, s.wx, s.wy));
            const shifted = { ...view, eyeX: view.eyeX + 100, eyeY: view.eyeY + 40 };
            const rivalOrigin = matchPredicted(samples, (s) => sampleBackdropLinear(catalog, "space_backdrop", shifted, s.wx, s.wy));
            const light = Number((m.gain / (p.lower ? BAND.tint : 1)).toFixed(3));
            report.probes.push({ label: p.label, light, match: m, rivalOrigin });
            assert.ok(m.rms <= 3.5, `${p.label} rms ${m.rms} (expected layered match)`);
            if (p.lower) {
              assert.ok(
                rivalOrigin.rms > m.rms + 3.0,
                `${p.label} shifted origin must match worse (${rivalOrigin.rms} vs ${m.rms})`,
              );
            }
            assert.ok(light >= 0.045 && light <= 0.45, `${p.label} light ${light}`);
          }
        }
        void gameplay;
      },
    });
  }, { flags: helpers.backends[backend] });

  // Open-space station deck: eye-follow parallax walk + video (free_build pinned to orbit gravity).
  const orbitPack = await stageProbePack(pack, scratchDir, `orbit-${backend}`, null, "orbit");
  const walkMap = join(scratchDir, `station-walk-${backend}.ron`);
  await writeFile(walkMap, STATION_WALK_MAP);
  await mkdir(join(output, "walk"), { recursive: true });
  await kit.withGuiBrowserSession(`p133-walk-${backend}`, async (session, expectNoConsoleErrors) => {
    await kit.runStagedGui({
      session, root, output: join(output, "walk"), staged: orbitPack, map: walkMap, mode: "free_build", web, expectNoConsoleErrors,
      play: async (cdp, gameplay) => {
        await waitFrames(cdp, 4);
        const st0 = await helpers.fetchState(gameplay.apiOrigin, gameplay.secret);
        const p0 = st0.entities.find((e) => e.entity === st0.sessions[0]?.entity);
        const beforeWalk = await cdp.screenshot();
        await recorder.capture(beforeWalk);
        await holdKeyFrames(cdp, KEY_D, 1400, recorder, 100);
        const midWalk = await cdp.screenshot();
        await recorder.capture(midWalk);
        const st1 = await helpers.fetchState(gameplay.apiOrigin, gameplay.secret);
        const p1 = st1.entities.find((e) => e.entity === st1.sessions[0]?.entity);
        assert.ok(p1.at.x > p0.at.x, `walk must advance pawn east (${p0.at.x} -> ${p1.at.x})`);
        const walkDiff = regionDiff(beforeWalk, midWalk, SKY_RECT, helpers.decode);
        report.walkDiff = walkDiff;
        report.walkedTiles = p1.at.x - p0.at.x;
        assert.ok(walkDiff.changed > 80, `walking must move layered stars (${walkDiff.changed})`);
        await holdKeyFrames(cdp, KEY_A, 1400, recorder, 100);
        await recorder.finish(midWalk);
      },
    });
  }, { flags: helpers.backends[backend] });

  // Sunward orange gas check (free_build pinned to sunward).
  const sunwardPack = await stageProbePack(pack, scratchDir, `sunward-${backend}`, null, "sunward");
  const sunMap = join(scratchDir, `sunward-${backend}.ron`);
  await writeFile(sunMap, SUNWARD_MAP);
  await mkdir(join(output, "sunward"), { recursive: true });
  await kit.withGuiBrowserSession(`p133-sunward-${backend}`, async (session, expectNoConsoleErrors) => {
    await kit.runStagedGui({
      session, root, output: join(output, "sunward"), staged: sunwardPack, map: sunMap, mode: "free_build", web, expectNoConsoleErrors,
      play: async (cdp) => {
        await waitFrames(cdp, 4);
        const png = await cdp.screenshot();
        if (recordDir) await writeFile(join(recordDir, "frames", "01-sunward-gas.png"), png);
        const stats = regionColorStats(png, SKY_RECT, helpers.decode);
        report.sunward = stats;
        assert.ok(stats.orangeExcess > 2.0, `sunward space_gas must tint warmer orange (${JSON.stringify(stats)})`);
      },
    });
  }, { flags: helpers.backends[backend] });

  // Reduced motion check: emulated prefers-reduced-motion freezes layered sky while pawn moves.
  await mkdir(join(output, "reduced"), { recursive: true });
  await kit.withGuiBrowserSession(`p133-reduced-${backend}`, async (session, expectNoConsoleErrors) => {
    await session.cdp.call("Emulation.setEmulatedMedia", {
      features: [{ name: "prefers-reduced-motion", value: "reduce" }],
    });
    await kit.runStagedGui({
      session, root, output: join(output, "reduced"), staged: orbitPack, map: walkMap, mode: "free_build", web, expectNoConsoleErrors,
      play: async (cdp, gameplay) => {
        await waitFrames(cdp, 4);
        const st0 = await helpers.fetchState(gameplay.apiOrigin, gameplay.secret);
        const p0 = st0.entities.find((e) => e.entity === st0.sessions[0]?.entity);
        const before = await cdp.screenshot();
        await holdKeyFrames(cdp, KEY_D, 900, null, 120);
        await delay(500);
        await waitFrames(cdp, 3);
        const after = await cdp.screenshot();
        const st1 = await helpers.fetchState(gameplay.apiOrigin, gameplay.secret);
        const p1 = st1.entities.find((e) => e.entity === st1.sessions[0]?.entity);
        assert.ok(p1.at.x > p0.at.x, `pawn must actually walk under reduced_motion (${p0.at.x} -> ${p1.at.x})`);
        const imgAfter = helpers.decode(after);
        const skySamples = [];
        let maxStar = 0;
        for (let y = SKY_RECT.y; y < SKY_RECT.y + SKY_RECT.height; y++) {
          for (let x = SKY_RECT.x; x < SKY_RECT.x + SKY_RECT.width; x++) {
            const i = 4 * (y * imgAfter.width + x);
            const r = imgAfter.rgba[i], g = imgAfter.rgba[i + 1], b = imgAfter.rgba[i + 2];
            if (r > maxStar) maxStar = r;
            if (g > maxStar) maxStar = g;
            if (b > maxStar) maxStar = b;
            skySamples.push({
              at: [x, y],
              wx: (x + 0.5 - imgAfter.width / 2) / 32,
              wy: (y + 0.5 - imgAfter.height / 2) / 32,
              rgb: imgAfter.rgba.subarray(i, i + 3),
            });
          }
        }
        assert.ok(maxStar > 25, `reduced_motion SKY_RECT must contain rendered stars (max=${maxStar})`);
        const restView = {
          eyeX: 0, eyeY: 0, anchorX: 0, anchorY: 0, driftedX: 0, driftedY: 0,
          clockS: 0, tilePx: 32, snapScale: 1, reducedMotion: true,
        };
        const restMatch = matchPredicted(skySamples, (s) => sampleBackdropLinear(catalog, "space_backdrop", restView, s.wx, s.wy));
        report.reducedMotionMatch = restMatch;
        assert.ok(restMatch.rms <= 1.5, `reduced_motion SKY_RECT must match origin [0,0] (${JSON.stringify(restMatch)})`);
        const diff = regionDiff(before, after, SKY_RECT, helpers.decode, 1);
        report.reducedMotionDiff = diff;
        report.reducedMotionWalked = p1.at.x - p0.at.x;
        assert.equal(diff.changed, 0, `reduced_motion must freeze sky (${JSON.stringify(diff)})`);
      },
    });
  }, { flags: helpers.backends[backend] });
  return report;
}

/** Scenario 2: shuttle takeoff drift acceleration, cruise, landing ease-out to rest. */
export async function runShuttleScenario({
  pack, root, web, output, backend, kit, helpers, recordDir, scratchDir,
}) {
  const staged = await stageProbePack(pack, scratchDir, `shuttle-${backend}`, SHUTTLE_SCRIPT);
  const mapPath = join(staged, "maps/p133_shuttle.ron");
  await writeFile(mapPath, DRIFT_PROBE_MAP);
  const recorder = new VideoRecorder(recordDir, "02-shuttle-takeoff-landing", scratchDir, 10);
  await recorder.start();
  const report = { backend };
  await mkdir(join(output, "shuttle"), { recursive: true });
  await kit.withGuiBrowserSession(`p133-shuttle-${backend}`, async (session, expectNoConsoleErrors) => {
    await kit.runStagedGui({
      session, root, output: join(output, "shuttle"), staged, map: mapPath, mode: "free_build", web, expectNoConsoleErrors,
      play: async (cdp) => {
        await waitFrames(cdp, 4);
        const restBefore = await cdp.screenshot();
        await recorder.capture(restBefore);
        const btn = await helpers.waitForLaidControl(cdp, /\/doc\/[^/]+\/[^/]+\/action\/0$/, {}, 10000);
        assert.ok(btn, "takeoff action button");
        await helpers.clickAt(cdp, btn.x, btn.y);
        const cruise1 = await captureSpan(cdp, recorder, 1800, 120);
        const cruise2 = await captureSpan(cdp, recorder, 1200, 120);
        const cruiseDiff = regionDiff(cruise1, cruise2, SKY_RECT, helpers.decode);
        report.cruiseDiff = cruiseDiff;
        assert.ok(cruiseDiff.changed > 150, `shuttle cruise must drift space (${cruiseDiff.changed})`);
        const landBtn = await helpers.waitForLaidControl(cdp, /\/doc\/[^/]+\/[^/]+\/action\/0$/, {}, 5000);
        assert.ok(landBtn, "land action button");
        await helpers.clickAt(cdp, landBtn.x, landBtn.y);
        await captureSpan(cdp, recorder, 2200, 120);
        const settled1 = await cdp.screenshot();
        await delay(900);
        const settled2 = await cdp.screenshot();
        const settledDiff = regionDiff(settled1, settled2, SKY_RECT, helpers.decode, 1);
        report.settledDiff = settledDiff;
        assert.equal(settledDiff.changed, 0, `shuttle sky must rest after ease-out (${settledDiff.changed})`);
        await recorder.finish(cruise2);
      },
    });
  }, { flags: helpers.backends[backend] });
  return report;
}

/** Scenario 3: planet viewer (no space backdrop) with moving space watch-camera window. */
export async function runPlanetWindowScenario({
  pack, root, web, output, backend, kit, helpers, recordDir, scratchDir,
}) {
  const staged = await stageProbePack(pack, scratchDir, `planet-${backend}`, PLANET_CAM_SCRIPT);
  const mapPath = join(staged, "maps/p133_planet.ron");
  await writeFile(mapPath, PLANET_VIEWER_MAP);
  await writeFile(join(staged, "maps/p133_space_room.ron"), SPACE_CAM_ROOM_MAP);
  const recorder = new VideoRecorder(recordDir, "03-planet-viewer-space-window", scratchDir, 10);
  await recorder.start();
  const report = { backend };
  await mkdir(join(output, "planet-window"), { recursive: true });
  await kit.withGuiBrowserSession(`p133-planet-${backend}`, async (session, expectNoConsoleErrors) => {
    await kit.runStagedGui({
      session, root, output: join(output, "planet-window"), staged, map: mapPath, mode: "free_build", web, expectNoConsoleErrors,
      play: async (cdp) => {
        const winBox = await helpers.waitForLaidControl(cdp, /\/watch-view\/space_window$/, {}, 12000);
        assert.ok(winBox, "space watch-camera window mounted");
        const snap = await helpers.packGeometry(cdp);
        const boxes = JSON.parse(snap.rects).boxes;
        const entry = Object.entries(boxes).find(([k]) => /\/watch-view\/space_window$/.test(k));
        assert.ok(entry, "watch-view box geometry");
        const rect = { x: entry[1].x + 6, y: entry[1].y + 6, width: entry[1].w - 12, height: entry[1].h - 12 };
        const frame1 = await cdp.screenshot();
        await recorder.capture(frame1);
        const frame2 = await captureSpan(cdp, recorder, 1800, 120);
        const camDiff = regionDiff(frame1, frame2, rect, helpers.decode);
        // Main planet soil below the platform stays clear of the watch window and static.
        const winBottom = entry[1].y + entry[1].h;
        const planetRect = winBottom < 510
          ? { x: 540, y: 530, width: 200, height: 100 }
          : { x: 540, y: 260, width: 200, height: 100 };
        const planetDiff = regionDiff(frame1, frame2, planetRect, helpers.decode, 1);
        report.watchWindowDiff = camDiff;
        report.planetGroundDiff = planetDiff;
        assert.ok(camDiff.changed > 80, `space watch window must move (${camDiff.changed})`);
        assert.equal(planetDiff.changed, 0, `planet main view must stay still (${planetDiff.changed})`);
        await recorder.finish(frame2);
      },
    });
  }, { flags: helpers.backends[backend] });
  return report;
}

/** Scenario 4: controlled remote body walking in space. */
export async function runControlledSpaceScenario({
  pack, root, web, output, backend, kit, helpers, recordDir, scratchDir,
}) {
  const orbitPack = await stageProbePack(pack, scratchDir, `ctrl-${backend}`, null, "orbit");
  const mapPath = join(scratchDir, `controlled-${backend}.ron`);
  await writeFile(mapPath, CONTROLLED_SPACE_MAP);
  const recorder = new VideoRecorder(recordDir, "04-controlled-body-space", scratchDir, 10);
  await recorder.start();
  const report = { backend };
  await mkdir(join(output, "controlled"), { recursive: true });
  await kit.withGuiBrowserSession(`p133-ctrl-${backend}`, async (session, expectNoConsoleErrors) => {
    await kit.runStagedGui({
      session, root, output: join(output, "controlled"), staged: orbitPack, map: mapPath, mode: "free_build", web, expectNoConsoleErrors,
      play: async (cdp, gameplay) => {
        const probe = kit.guiProbeKit(cdp, [0, 0]);
        const deps = { fetchState: helpers.fetchState };
        const api = [gameplay.apiOrigin, gameplay.secret];
        const playerOf = (st) => st.entities.find((e) => e.entity === st.sessions[0]?.entity);
        const shellOf = (st) => st.entities.find((e) => e.proto === "android_shell");
        await helpers.waitForLaidControl(cdp, /\/hand\/0\/pick$/, {}, 10000);
        await waitFrames(cdp, 4);
        await helpers.tapKey(cdp, KEY_MINUS);
        await delay(250);
        const initial = await waitForState(deps, ...api, (st) => playerOf(st)?.at && shellOf(st)?.at, "player and android shell");
        const player = playerOf(initial);
        const shell = shellOf(initial);
        const laptop = await probe.css({ x: player.at.x - 0.5, y: player.at.y + 0.5 });
        const android = await probe.css({ x: shell.at.x + 0.5, y: shell.at.y + 0.5 });
        for (const expected of ["off", "on"]) {
          await secondaryClick(cdp, laptop);
          await waitForState(deps, ...api, (st) => st.entities.some((e) => e.proto === "laptop" && e.state === expected), `laptop state ${expected}`);
        }
        await helpers.clickAt(cdp, laptop.x, laptop.y);
        await waitForState(deps, ...api, (st) => playerOf(st)?.hands?.[0] != null, "operator picked up laptop");
        await delay(200);
        await helpers.clickAt(cdp, android.x, android.y);
        const useSelf = await helpers.waitForLaidControl(cdp, /\/use_self$/, {}, 5000);
        assert.ok(useSelf, "use_self control on android shell");
        await helpers.clickAt(cdp, useSelf.x, useSelf.y);
        const launch = await helpers.waitForLaidControl(cdp, /\/app\/\d+\/launch$/, {}, 5000);
        assert.ok(launch, "laptop launch control");
        await helpers.clickAt(cdp, launch.x, launch.y);
        const vp = await helpers.waitForLaidControl(cdp, /\/remote-viewport$/, {}, 8000);
        assert.ok(vp, "remote viewport opened");
        const snap = await helpers.packGeometry(cdp);
        const boxes = JSON.parse(snap.rects).boxes;
        const entry = Object.entries(boxes).find(([k]) => /\/remote-viewport$/.test(k));
        // Sample strictly north of the open-space catwalk inside remote-viewport (no android/floor/structures).
        const rect = {
          x: Math.round(entry[1].x + entry[1].w * 0.25),
          y: Math.round(entry[1].y + 72),
          width: Math.round(entry[1].w * 0.5),
          height: Math.round(entry[1].h * 0.16),
        };
        const shellBefore = shellOf(await helpers.fetchState(...api));
        const before = await cdp.screenshot();
        const beforeImg = helpers.decode(before);
        let brightStars = 0;
        for (let y = rect.y; y < rect.y + rect.height; y++) {
          for (let x = rect.x; x < rect.x + rect.width; x++) {
            const i = 4 * (y * beforeImg.width + x);
            if (Math.max(beforeImg.rgba[i], beforeImg.rgba[i + 1], beforeImg.rgba[i + 2]) > 20) brightStars++;
          }
        }
        assert.ok(brightStars > 10, `remote space strip must contain rendered stars (${brightStars})`);
        await recorder.capture(before);
        await holdKeyFrames(cdp, KEY_D, 1100, recorder, 110);
        const after = await cdp.screenshot();
        await recorder.capture(after);
        const shellAfter = shellOf(await helpers.fetchState(...api));
        assert.ok(
          shellAfter.at.x > shellBefore.at.x,
          `android shell must walk east (${shellBefore.at.x} -> ${shellAfter.at.x})`,
        );
        const diff = regionDiff(before, after, rect, helpers.decode);
        report.remoteSpaceDiff = diff;
        report.remoteWalkedTiles = shellAfter.at.x - shellBefore.at.x;
        report.remoteSpaceStars = brightStars;
        assert.ok(diff.changed > 40, `controlled body space strip must move stars (${diff.changed})`);
        await holdKeyFrames(cdp, KEY_A, 900, recorder, 110);
        await recorder.finish(after);
      },
    });
  }, { flags: helpers.backends[backend] });
  return report;
}

/** Scenario 5: serverless pack title (ZERO atlas fetches!) + preparing lobby drifting backdrop. */
export async function runTitleAndLobbyScenario({
  pack, root, web, output, backend, catalog, kit, helpers, recordDir, scratchDir,
}) {
  const recorder = new VideoRecorder(recordDir, "05-title-and-lobby", scratchDir, 10);
  await recorder.start();
  const report = { backend };
  const deps = {
    PACK: pack,
    ENGINE: root,
    PACK_WEB: web,
    OPEN_LINE: helpers.OPEN_LINE,
    API_LINE: helpers.API_LINE,
    stopChild: helpers.stopChild,
  };
  const devScratch = await createLiveScratch(`p133-title-${backend}`);
  await kit.withGuiBrowserSession(`p133-title-${backend}`, async (session, expectNoConsoleErrors) => {
    const { cdp } = session;
    const requested = [];
    const listener = (msg) => {
      if (msg.method === "Network.requestWillBeSent") requested.push(msg.params.request.url);
    };
    const srv = await startDev(deps, devScratch.dir, `title-${backend}`, {
      mode: "space_station", mapRel: "tests/maps/Box.ron", playtest: false, scratch: devScratch,
    });
    await cdp.call("Network.enable");
    cdp.listeners.add(listener);
    try {
      await cdp.call("Emulation.setDeviceMetricsOverride", { width: 1280, height: 900, deviceScaleFactor: 1, mobile: false });
      await cdp.navigate("about:blank");
      requested.length = 0;
      session.baselineAtNavigation();
      await cdp.navigate(`${srv.gatewayOrigin}/?title&session-trace`);
      await delay(1400);
      const title1 = await cdp.screenshot();
      if (recordDir) await writeFile(join(recordDir, "frames", "05-title-key.png"), title1);
      await recorder.capture(title1);
      const title2 = await captureSpan(cdp, recorder, 1400, 140);
      const servedText = await (await fetch(`${srv.gatewayOrigin}/gateway/servers/local/assets/delivery.ron`)).text();
      const { atlasShas: servedAtlasShas, bgMap: servedBgMap } = parseDeliveryShas(servedText);
      const menuLayers = catalog.backgrounds.get(catalog.menuBackground.name).layers;
      const expectedMenuShas = [...new Set(menuLayers.map((l) => servedBgMap.get(l.image)).filter(Boolean))];
      const unpinnedShas = [...servedBgMap.values()].filter((sha) => !expectedMenuShas.includes(sha));
      const perfUrls = await cdp.evaluate("performance.getEntriesByType('resource').map(e => e.name)");
      const allUrls = [...new Set([...requested, ...perfUrls])];
      const allAtlasHits = allUrls.filter((u) => u.includes("atlas.ron")
        || [...catalog.atlasShas].some((sha) => u.includes(sha))
        || [...servedAtlasShas].some((sha) => u.includes(sha)));
      const fetchedMenuShas = expectedMenuShas.filter((sha) => allUrls.some((u) => u.includes(sha)));
      const fetchedUnpinnedShas = unpinnedShas.filter((sha) => allUrls.some((u) => u.includes(sha)));
      report.titleAtlasFetches = allAtlasHits;
      report.titleBgFetches = fetchedMenuShas.length;
      report.titleUnpinnedBgFetches = fetchedUnpinnedShas;
      assert.deepEqual(allAtlasHits, [], `title must fetch ZERO atlas files: ${allAtlasHits}`);
      assert.equal(expectedMenuShas.length, 3, `expected 3 canonicalized menu layer PNGs in served delivery.ron`);
      assert.equal(fetchedMenuShas.length, expectedMenuShas.length,
        `title must fetch all ${expectedMenuShas.length} pinned menu layer PNGs (saw ${fetchedMenuShas.length})`);
      assert.deepEqual(fetchedUnpinnedShas, [], `title must not fetch unpinned background PNGs: ${fetchedUnpinnedShas}`);
      const titleDiff = regionDiff(title1, title2, { x: 40, y: 40, width: 280, height: 600 }, helpers.decode);
      report.titleDriftDiff = titleDiff;
      assert.ok(titleDiff.changed > 80, `title backdrop must drift (${titleDiff.changed})`);

      // 5b: Preparing lobby backdrop (non-playtest space_station round).
      await cdp.navigate("about:blank");
      session.baselineAtNavigation();
      await cdp.navigate(`${srv.gatewayOrigin}/?session-trace`);
      await helpers.joinFromTitle(cdp, srv.apiOrigin, srv.apiSecret);
      const prepName = await helpers.waitForLaidControl(cdp, /\/preparation\/name$/, {}, 15000);
      assert.ok(prepName, "preparing lobby mounted");
      await delay(600);
      const lobby1 = await cdp.screenshot();
      if (recordDir) await writeFile(join(recordDir, "frames", "05-lobby-key.png"), lobby1);
      await recorder.capture(lobby1);
      const lobby2 = await captureSpan(cdp, recorder, 1400, 140);
      const lobbyDiff = regionDiff(lobby1, lobby2, { x: 1236, y: 80, width: 40, height: 600 }, helpers.decode);
      report.lobbyDriftDiff = lobbyDiff;
      assert.ok(lobbyDiff.changed > 80, `lobby backdrop must drift (${lobbyDiff.changed})`);
      await recorder.finish(lobby2);
      expectNoConsoleErrors(session);
    } finally {
      await cdp.call("Emulation.clearDeviceMetricsOverride").catch(() => {});
      cdp.listeners.delete(listener);
      srv.untrack();
      await helpers.stopChild(srv.child).catch(() => {});
      await devScratch.release();
    }
  }, { flags: helpers.backends[backend] });
  return report;
}
