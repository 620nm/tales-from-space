#!/usr/bin/env node
// node tools/live/perspectives-live.mjs ENGINE [--web PACK_WEB]
// Real --playtest gateway, stamped GUI and baked pack. Keep evidence in
// target/ outside the disposable Chrome profile and server audit directory.
import assert from "node:assert/strict";
import { mkdtemp, readFile, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { pathToFileURL } from "node:url";
import {
  assertCleanConsole, createLiveScratch, delay, dragBetween, ledgerCursor, loadLiveDeps,
  openGui, startDev, typeKeyDown, waitForBoxGone, waitForBoxKey, waitForControl,
  waitForLedger, waitForState, waitForStatus, withWatchdog,
} from "./harness.mjs";
import { exerciseConsole, prepareConsole } from "./perspectives-console.mjs";
import { farStop, writePerspectiveMap } from "./perspectives-map.mjs";

const deps = await loadLiveDeps();
const fromEngine = path => import(pathToFileURL(join(deps.ENGINE, "tools", path)).href);
const { probeKit } = await fromEngine("scene-look-stage.mjs");
const { decode } = await fromEngine("ui-lab/png.mjs");
const { canvasPicture, countChangedPixels } = await fromEngine("gui-web-join/browser-controls.mjs");
const remoteNode = (path) => new RegExp(String.raw`/remote/\d+(?:/android_[^/]+|:[0-9a-f]+)/${path}$`);
const hand = (index, suffix = "") => remoteNode("i\\d+/hand/" + index + "/pick" + suffix);
const remoteHand = hand(0);
const remoteIcon = hand(0, "/icon");
const viewport = /\/remote-viewport$/;

async function waitForRemote(cdp, expression) {
  await probeKit(cdp, [0, 0]).until("perspectives", expression, async () => ({
    ok: await cdp.evaluate("__perspectiveTrace.remote?." + expression),
    why: "waiting for the remote HUD",
  }));
}

async function click(cdp, pattern) {
  const { x, y } = await waitForControl(deps, cdp, pattern, String(pattern));
  await deps.clickAt(cdp, x, y);
}

async function secondary(cdp, { x, y }) {
  await cdp.call("Input.dispatchMouseEvent", { type: "mouseMoved", x, y });
  for (const [type, buttons] of [["mousePressed", 2], ["mouseReleased", 0]]) {
    await cdp.call("Input.dispatchMouseEvent", { type, x, y, button: "right", buttons, clickCount: 1 });
  }
}

const webgpu = new WeakSet();

async function picture(cdp, rect) {
  if (webgpu.has(cdp)) {
    const png = await canvasPicture(cdp, rect);
    assert.ok(png, "WebGPU canvas export unavailable");
    return png;
  }
  if (!rect) return cdp.screenshot();
  const { data } = await cdp.call("Page.captureScreenshot", {
    format: "png", captureBeyondViewport: false, clip: { ...rect, scale: 1 },
  });
  return Buffer.from(data, "base64");
}

async function crop(cdp, evidence, name, rect) {
  const png = await picture(cdp, rect);
  await writeFile(join(evidence, name + ".png"), png);
  return png;
}

async function controlRect(cdp, pattern) {
  const { box } = await waitForBoxKey(deps, cdp, pattern, String(pattern));
  const { x, y } = await waitForControl(deps, cdp, pattern, String(pattern));
  const width = Math.round(box.w), height = Math.round(box.h);
  return { x: x - Math.floor(width / 2), y: y - Math.floor(height / 2), width, height };
}

// Observe only. The page still decodes, schedules and plays its own sounds.
// Starts alone cannot attribute a cue to one ear when both bodies are nearby.
function observePresentation() {
  const trace = globalThis.__perspectiveTrace = { starts: [], remote: null };
  const start = AudioBufferSourceNode.prototype.start;
  AudioBufferSourceNode.prototype.start = function(...args) {
    const result = start.apply(this, args);
    const pcm = this.buffer?.getChannelData(0);
    let peak = 0;
    if (pcm) for (const value of pcm) peak = Math.max(peak, Math.abs(value));
    trace.starts.push({ samples: pcm?.length, peak, context: this.context.state });
    return result;
  };
  const post = Worker.prototype.postMessage;
  Worker.prototype.postMessage = function(msg, ...rest) {
    if (typeof msg === "string" && msg.includes("view_json")) {
      try {
        const { remote, hover } = JSON.parse(JSON.parse(msg).view_json).state;
        trace.hover = hover;
        if (remote?.active) trace.remote = remote;
      } catch {}
    }
    return post.call(this, msg, ...rest);
  };
}

async function launch(cdp, state, player, shell, api, evidence) {
  await waitForControl(deps, cdp, /\/hand\/0\/pick$/, "primary hands");
  const scene = probeKit(cdp, [0, 0]);
  await scene.until("perspectives", "primary camera", async () => ({
    ok: (await cdp.evaluate("globalThis.__camera?.()?.ppt")) > 0,
    why: "waiting for a painted map",
  }));
  await deps.tapKey(cdp, { code: "Minus", key: "-", windowsVirtualKeyCode: 189, nativeVirtualKeyCode: 189 });
  await delay(200);
  const tool = await scene.css({ x: shell.at.x + 1.5, y: shell.at.y + 0.5 });
  const hover = await wrenchHover(cdp, evidence, tool, "primary");
  const laptop = await scene.css({ x: player.at.x - 0.5, y: player.at.y + 0.5 });
  const android = await scene.css({ x: shell.at.x + 0.5, y: shell.at.y + 0.5 });
  for (const expected of ["off", "on"]) {
    await secondary(cdp, laptop);
    await waitForState(deps, ...api, st => st.entities.some(e =>
      e.proto === "laptop" && e.state === expected), `laptop state ${expected}`);
  }
  await deps.clickAt(cdp, laptop.x, laptop.y);
  const held = await state(p => p.hands[0] != null, "operator picked up the laptop");
  await waitForBoxKey(deps, cdp, /\/hand\/0\/pick\/icon$/, "primary laptop sprite");
  await deps.clickAt(cdp, android.x, android.y);
  await delay(300);
  await click(cdp, /\/use_self$/);
  await click(cdp, /\/app\/\d+\/launch$/);
  await waitForBoxKey(deps, cdp, remoteHand, "android hand");
  return { laptop: held.player.hands[0], hover };
}

// Match the baked sample even if a separate stream (such as ambient
// audio) also starts. The final Vorbis granule counts decoded PCM frames.
async function soundFrames(name) {
  const assets = join(deps.PACK_WEB, "assets");
  const delivery = await readFile(join(assets, "delivery.ron"), "utf8");
  const sha = delivery.match(new RegExp(String.raw`"${name}",\s*\(\s*sha256:\s*"([0-9a-f]+)"`))?.[1];
  assert.ok(sha, "missing sound in this bake: " + name);
  const ogg = await readFile(join(assets, "obj", sha + ".ogg"));
  const last = ogg.lastIndexOf("OggS");
  assert.ok(last >= 0 && (ogg[last + 5] & 4), "missing final Vorbis page");
  return Number(ogg.readBigUInt64LE(last + 6));
}

async function wrenchHover(cdp, evidence, target, label) {
  await cdp.call("Input.dispatchMouseEvent", { type: "mouseMoved", ...target });
  await waitForBoxKey(deps, cdp, /\/hover\/name$/, "wrench hover");
  // A stationary pointer must retain the card across primary and camera frames.
  await delay(500);
  const rect = await controlRect(cdp, /\/hover\/preview$/);
  const preview = await crop(cdp, evidence, label + "-preview", rect);
  const { rgba } = decode(preview);
  let detail = 0;
  for (let i = 0; i < rgba.length; i += 4) if (rgba[i] > 75) detail++;
  assert.ok(detail > 20, label + " wrench preview is blank");
  const row = await cdp.evaluate("__perspectiveTrace.hover");
  assert.equal(row.name, "wrench");
  assert.equal(!!row.remote, label === "controlled");
  assert.ok(row.name_label && row.appearance);
  const actions = row.actions.map(a => a.id);
  assert.ok(actions.includes("engine.action.take") && actions.includes("engine.action.examine"));
  console.log("Hover", label, { detail, actions });
  return { preview, name: row.name_label, actions };
}

async function inspectTool(cdp, evidence, target, primary) {
  const controlled = await wrenchHover(cdp, evidence, target, "controlled");
  assert.deepEqual(controlled.name, primary.name);
  assert.deepEqual(controlled.actions, primary.actions);
  assert.equal(countChangedPixels(primary.preview, controlled.preview), 0, "wrench previews differ");
  await writeFile(join(evidence, "hover.png"), await picture(cdp));
  await secondary(cdp, target);
  const close = remoteNode("context-close");
  await waitForControl(deps, cdp, close, "remote context");
  await writeFile(join(evidence, "context.png"), await picture(cdp));
  await click(cdp, close);
  await waitForBoxGone(deps, cdp, close, "closed remote context");
}

async function pickup(cdp, evidence, state, target, label) {
  const frames = await soundFrames("wrench_pickup");
  const rect = await controlRect(cdp, remoteHand);
  await waitForBoxGone(deps, cdp, remoteIcon, "initially empty remote hand");
  const before = await crop(cdp, evidence, label + "-empty", rect);
  await delay(500);
  const cursor = await cdp.evaluate("__perspectiveTrace.starts.length");
  await deps.clickAt(cdp, target.x, target.y);
  const { shell } = await state((_, s) => s.hands[0] != null, "android picked up the wrench");
  // No hand control, key press or swap may refresh the HUD before this check.
  await waitForBoxKey(deps, cdp, remoteIcon, "remote hand icon immediately after pickup");
  const sprite = await cdp.evaluate("__perspectiveTrace.remote?.state?.inventory?.hands?.[0]?.sprite");
  assert.equal(sprite, "wrench");
  assert.deepEqual(await controlRect(cdp, remoteHand), rect);
  const after = await crop(cdp, evidence, label + "-held", rect);
  await writeFile(join(evidence, label + "-pickup.png"), await picture(cdp));
  const changed = countChangedPixels(before, after);
  assert.ok(changed > 12, `remote hand sprite changed only ${changed} pixels`);
  await probeKit(cdp, [0, 0]).until("perspectives", "pickup audio", async () => ({
    ok: await cdp.evaluate(`__perspectiveTrace.starts.slice(${cursor}).some(a => a.samples === ${frames})`),
    why: "waiting for a Web Audio buffer to play",
  }));
  await delay(200);
  const starts = (await cdp.evaluate(`__perspectiveTrace.starts.slice(${cursor})`))
    .filter(a => a.samples === frames);
  assert.equal(starts.length, 1, `${label} pickup should play exactly once`);
  assert.equal(starts[0].context, "running");
  assert.ok(starts[0].peak > 0, "pickup sound has no signal");
  console.log({ label, sprite, changed, audio: starts[0] });
  return { item: shell.hands[0], audio: starts[0] };
}

async function transfer(cdp, evidence, state, item, from, to) {
  const source = await waitForControl(deps, cdp, hand(from), "occupied remote hand");
  const destination = await waitForControl(deps, cdp, hand(to), "empty remote hand");
  await dragBetween(cdp, source, destination);
  await state((_, s) => s.hands[from] === null && s.hands[to] === item, "android transferred the same tool");
  await waitForBoxGone(deps, cdp, hand(from, "/icon"), "emptied source hand");
  await waitForBoxKey(deps, cdp, hand(to, "/icon"), "destination hand icon");
  await writeFile(join(evidence, "transfer-" + to + ".png"), await picture(cdp));
}

async function move(cdp, state, destination) {
  const key = { code: "KeyD", key: "d", windowsVirtualKeyCode: 68, nativeVirtualKeyCode: 68 };
  await cdp.call("Input.dispatchKeyEvent", { type: "keyDown", ...key });
  try {
    await state((_, s) => s.at.x >= destination, "android moved east to " + destination);
  } finally {
    await cdp.call("Input.dispatchKeyEvent", { type: "keyUp", ...key });
  }
  await delay(350);
}

// The principal axis of the changed pixels follows the wrench regardless
// of translation. Exclude the hand, landing tile and pointer overlay.
function wrenchAxis(background, frame, tile) {
  const { width, height, rgba } = decode(frame);
  let n = 0, sx = 0, sy = 0, xx = 0, yy = 0, xy = 0;
  for (let y = 0; y < height; y++) {
    for (let x = Math.ceil(tile / 2); x < width - 1.5 * tile; x++) {
      const i = 4 * (y * width + x);
      if (Math.abs(rgba[i + 1] - background.rgba[i + 1]) < 12) continue;
      n++;
      sx += x; sy += y;
      xx += x * x; yy += y * y; xy += x * y;
    }
  }
  if (n < 20) return null;
  xx -= sx * sx / n;
  yy -= sy * sy / n;
  xy -= sx * sy / n;
  const anisotropy = Math.hypot(xx - yy, 2 * xy) / (xx + yy);
  if (anisotropy < 0.45 || (xx + yy) / n > tile * tile / 3) return null;
  return { x: sx / n, angle: 0.5 * Math.atan2(2 * xy, xx - yy) };
}

async function throwWrench(cdp, evidence, api, center, tile, wrench) {
  const seq = await ledgerCursor(...api);
  await click(cdp, remoteNode("throw_mode"));
  await waitForRemote(cdp, "state?.throwing === true");
  const lane = { x: center.x, y: center.y - 2 * tile, width: 7 * tile, height: 3 * tile };
  const background = decode(await crop(cdp, evidence, "aim", lane));
  await deps.clickAt(cdp, center.x + 6 * tile, center.y);
  await cdp.call("Input.dispatchMouseEvent", { type: "mouseMoved", x: 4, y: 4 });
  const times = [], axes = [];
  const start = performance.now();
  for (let i = 0; i < 16; i++) {
    times.push(Math.round(performance.now() - start));
    const frame = await crop(cdp, evidence, `flight-${String(i).padStart(2, "0")}`, lane);
    const axis = wrenchAxis(background, frame, tile);
    if (axis) axes.push(axis);
    if (performance.now() - start > 1200) break;
  }
  await waitForLedger(...api, seq, rows => rows.some(r =>
    r.event === "threw" && r.item_id === wrench), "android threw the picked-up wrench");
  await waitForBoxGone(deps, cdp, remoteIcon, "remote hand sprite after throw");
  console.log({ flightFramesMs: times, axes });
  assert.ok(axes.some(a => axes.some(b =>
    b.x - a.x > tile / 2 && Math.abs(Math.sin(a.angle - b.angle)) > 0.6
  )), "the wrench must rotate while traversing the camera");
}

async function compareWorld(cdp, shell, tile, evidence, repeat, name) {
  const scene = probeKit(cdp, [0, 0]);
  const rect = await controlRect(cdp, viewport);
  // The laid box includes the viewport's 1 px edge. Snap the camera
  // center in its content area to a whole texel at this zoom.
  const snap = extent => 1 + repeat * Math.round((extent / 2 - 1) / repeat);
  const center = { x: rect.x + snap(rect.width), y: rect.y + snap(rect.height) };
  const actor = await scene.css({ x: shell.at.x + 0.5, y: shell.at.y + 0.5 });
  assert.equal(await scene.tileCss(), tile);
  await cdp.call("Input.dispatchMouseEvent", { type: "mouseMoved", x: 4, y: 4 });
  await delay(300);
  const png = await picture(cdp);
  await writeFile(join(evidence, name + ".png"), png);
  const { width, rgba } = decode(png);
  const pixel = (point, x, y) => 4 * ((Math.round(point.y) + y) * width + Math.round(point.x) + x);
  let mismatched = 0, lit = 0, count = 0;
  // Compare the same six by three visible tiles in a single presented frame.
  const pitch = tile * repeat;
  for (let y = -pitch; y < 2 * pitch; y++) {
    for (let x = -3 * pitch; x < 3 * pitch; x++) {
      const a = pixel(actor, Math.floor(x / repeat), Math.floor(y / repeat));
      const b = pixel(center, x, y);
      if (rgba[a + 1] > 35) lit++;
      if (rgba[a] !== rgba[b] || rgba[a + 1] !== rgba[b + 1] || rgba[a + 2] !== rgba[b + 2]) {
        mismatched++;
      }
      count++;
    }
  }
  console.log({ rect, actor, center, pitch, count, mismatched, lit });
  assert.ok(lit > count / 3, "the primary sample must include the lit room");
  assert.equal(mismatched, 0, "primary and controlled world pixels must agree");
}

async function exercise(tab, srv, evidence) {
  const { cdp } = tab;
  const api = [srv.apiOrigin, srv.apiSecret];
  const player = st => st.entities.find(e => e.entity === st.sessions[0]?.entity);
  const shell = st => st.entities.find(e => e.proto === "android_shell");
  const state = async (holds, label) => {
    const st = await waitForState(deps, ...api, st =>
      player(st)?.hands && shell(st)?.hands && holds(player(st), shell(st)), label);
    return { player: player(st), shell: shell(st) };
  };
  const initial = await state((p, s) => p.hands[0] === null && s.hands[0] === null, "two empty hands");
  const { laptop, hover } = await launch(cdp, state, initial.player, initial.shell, api, evidence);
  // At DPR 1 the secondary camera uses the pack's native tile density.
  const atlas = await readFile(join(deps.PACK_WEB, "assets/atlas.ron"), "utf8");
  const tile = Number(atlas.match(/\btile:\s*(\d+)/)?.[1]);
  assert.ok(tile > 0, "missing baked atlas tile size");
  const center = await waitForControl(deps, cdp, viewport, "laptop viewport");
  await compareWorld(cdp, initial.shell, tile, evidence, 1, "shared-world");
  await deps.tapKey(cdp, { code: "Equal", key: "=", windowsVirtualKeyCode: 187, nativeVirtualKeyCode: 187 });
  await delay(250);
  await compareWorld(cdp, initial.shell, tile, evidence, 2, "zoomed");
  const at = { x: center.x + 4 * tile, y: center.y };
  await cdp.call("Input.dispatchMouseEvent", { type: "mouseMoved", ...at });
  await cdp.call("Input.dispatchMouseEvent", { type: "mouseWheel", ...at, deltaX: 0, deltaY: 120 });
  await delay(250);
  await compareWorld(cdp, initial.shell, tile, evidence, 1, "restored");
  const tool = { x: center.x + tile, y: center.y };
  await inspectTool(cdp, evidence, tool, hover);
  const near = await pickup(cdp, evidence, state, tool, "near");
  await move(cdp, state, initial.shell.at.x + 1);
  await throwWrench(cdp, evidence, api, center, tile, near.item);
  await move(cdp, state, farStop);
  const apart = await state((p, s) => s.at.x - p.at.x > 32, "operator out of earshot");
  console.log({ operator: apart.player.at, controlled: apart.shell.at });
  const far = await pickup(cdp, evidence, state, { x: center.x, y: center.y - tile }, "remote");
  assert.deepEqual(far.audio, near.audio, "the remote ear plays the same wrench sample");
  await transfer(cdp, evidence, state, far.item, 0, 1);
  await transfer(cdp, evidence, state, far.item, 1, 0);
  await click(cdp, remoteNode("drop"));
  await state((_, s) => s.hands[0] === null, "distant shell dropped its tool");
  const seq = await ledgerCursor(...api);
  await click(cdp, remoteNode("chat"));
  await delay(200);
  await typeKeyDown(cdp, "shell check");
  await deps.pressEnter(cdp);
  await waitForLedger(...api, seq, rows => rows.some(r =>
    r.event === "said" && r.text === "shell check"), "remote speech");
  await waitForRemote(cdp, 'log?.some(line => line.text === "shell check")');
  await waitForBoxKey(deps, cdp, remoteNode("log/\\d+.*"), "remote chat log");
  await writeFile(join(evidence, "speech.png"), await picture(cdp));
  await click(cdp, /\/close_app$/);
  await waitForBoxGone(deps, cdp, viewport, "disconnected viewport");
  await waitForBoxGone(deps, cdp, remoteHand, "disconnected controls");
  const final = await state((p, s) => p.hands[0] === laptop && s.hands[0] === null, "independent hands");
  assert.deepEqual(final.player.at, initial.player.at);
}

async function run(label, evidence, dimensions, consoleSession) {
  const scratch = await createLiveScratch(label);
  let chrome, srv, tab;
  try {
    const session = consoleSession ? { ...deps, PACK: await prepareConsole(deps.PACK, scratch.dir) } : deps;
    chrome = await deps.launchChrome({ profileDir: join(scratch.dir, "chrome") });
    assert.ok(chrome, "no Chromium binary found (set CHROME)");
    scratch.track(() => chrome.process?.kill("SIGTERM"));
    srv = await startDev(session, scratch.dir, label, {
      mode: "free_build", mapRel: await writePerspectiveMap(scratch.dir, session.PACK), playtest: true, scratch,
    });
    await withWatchdog(label, 180_000, async () => {
      tab = await openGui(session, chrome, srv, dimensions);
      const renderer = await tab.cdp.evaluate(`(async () => {
        const canvas = document.querySelector("canvas");
        if (canvas.getContext("webgpu")) {
          const adapter = await navigator.gpu.requestAdapter();
          return ["WebGPU", adapter?.info?.description || adapter?.info?.architecture];
        }
        const gl = canvas.getContext("webgl2");
        if (!gl) throw Error("No camera presentation context");
        const info = gl.getExtension("WEBGL_debug_renderer_info");
        return ["WebGL2", info && gl.getParameter(info.UNMASKED_RENDERER_WEBGL)];
      })()`);
      if (renderer[0] === "WebGPU") webgpu.add(tab.cdp);
      console.log(label, renderer);
      await tab.cdp.evaluate(`(${observePresentation})()`);
      if (consoleSession) {
        await exerciseConsole({ deps: session, tab, srv, evidence, decode, soundFrames, controlRect, picture });
      } else {
        await exercise(tab, srv, evidence);
      }
      const status = await waitForStatus(srv.apiOrigin, s => s.phase === "playing", "still playing");
      assert.equal(status.item_anomalies ?? 0, 0);
      assert.equal(status.ledger_sink_fault ?? null, null);
      assertCleanConsole(tab, label);
    });
    console.log("ok   ", label);
  } catch (error) {
    if (tab) await picture(tab.cdp)
      .then(png => writeFile(join(evidence, label + "-failure.png"), png)).catch(() => {});
    throw error;
  } finally {
    tab?.cdp.close();
    if (srv) await deps.stopChild(srv.child).catch(() => {});
    await chrome?.stop().catch(() => {});
    await scratch.release();
  }
}

async function main() {
  const evidence = await mkdtemp(join(deps.PACK, "target", "perspectives-"));
  console.log("Evidence", evidence);
  await run("perspectives-live", evidence, { width: 2688, height: 1000 }, false);
  await run("perspectives-console", evidence, { width: 1440, height: 900 }, true);
}

main().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
