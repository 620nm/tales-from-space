// Shared helpers for Tales from Space live browser checks on the real root
// GPUI wasm client (`xtask dev` + `tools/ui-lab/cdp.mjs` + `gui-web-join.mjs`).
// Scratch directories live under this pack's gitignored `target/`, never OS temp.
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { existsSync, mkdirSync, rmSync } from "node:fs";
import { mkdir, mkdtemp, rm } from "node:fs/promises";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

export const PACK = resolve(dirname(fileURLToPath(import.meta.url)), "../..");
export const delay = (ms) => new Promise((done) => setTimeout(done, ms));
export const ARROW_DOWN = { code: "ArrowDown", key: "ArrowDown", windowsVirtualKeyCode: 40, nativeVirtualKeyCode: 40 };
export const ESCAPE_KEY = { code: "Escape", key: "Escape", windowsVirtualKeyCode: 27, nativeVirtualKeyCode: 27 };

const BENIGN_CONSOLE = /WebGPU|Dual-source/;

export async function loadLiveDeps(argv = process.argv.slice(2)) {
  const firstPositional = argv[0] && !argv[0].startsWith("-") ? argv[0] : null;
  const engine = resolve(firstPositional ?? process.env.LUNATIC_ENGINE ?? join(PACK, "../lunatic"));
  const webIdx = argv.indexOf("--web");
  const packWeb = resolve(webIdx >= 0 ? argv[webIdx + 1] : process.env.LUNATIC_PACK_WEB ?? join(PACK, "target/web"));

  for (const file of ["gui_bg.wasm", "protocol-stamp.json", "index.html"]) {
    const full = join(engine, "target/gui-web", file);
    if (!existsSync(full)) {
      throw Error(`missing stamped GUI client (${full}): build it with \`cd ${engine} && sh tools/build-gui-web.sh\``);
    }
  }

  const { Cdp, launchChrome } = await import(pathToFileURL(join(engine, "tools/ui-lab/cdp.mjs")).href);
  const devHarness = await import(pathToFileURL(join(engine, "tools/ui-lab/dev-harness.mjs")).href);
  const liveServices = await import(pathToFileURL(join(engine, "tools/ui-lab/live-services.mjs")).href);
  const joinMod = await import(pathToFileURL(join(engine, "tools/gui-web-join.mjs")).href);
  return {
    PACK,
    ENGINE: engine,
    PACK_WEB: packWeb,
    Cdp,
    launchChrome,
    LAUNCHER_READY_MS: devHarness.LAUNCHER_READY_MS,
    writeDevApiKeys: devHarness.writeDevApiKeys,
    requestStop: liveServices.requestStop,
    spawnDevLauncher: liveServices.spawnDevLauncher,
    API_LINE: joinMod.API_LINE,
    OPEN_LINE: joinMod.OPEN_LINE,
    TAB_KEY: joinMod.TAB_KEY,
    CDP_SHIFT: joinMod.CDP_SHIFT,
    clickAt: joinMod.clickAt,
    fetchState: joinMod.fetchState,
    joinFromTitle: joinMod.joinFromTitle,
    packGeometry: joinMod.packGeometry,
    pressEnter: joinMod.pressEnter,
    stopChild: joinMod.stopChild,
    tapKey: joinMod.tapKey,
    waitForLaidControl: joinMod.waitForLaidControl,
  };
}

/** Creates a scratch directory under this pack's `target/browser-scratch`, swept on exit. */
export async function createLiveScratch(prefix) {
  const root = join(PACK, "target", "browser-scratch");
  mkdirSync(root, { recursive: true });
  const dir = await mkdtemp(join(root, `${prefix}-`));
  let released = false;
  const cleanups = new Set();
  const sweep = () => {
    if (released) return;
    released = true;
    try { rmSync(dir, { recursive: true, force: true, maxRetries: 5, retryDelay: 100 }); } catch {}
  };
  const runCleanupsSync = () => {
    for (const fn of [...cleanups]) {
      try { fn(); } catch {}
    }
    cleanups.clear();
  };
  process.once("exit", () => {
    runCleanupsSync();
    sweep();
  });
  let handlingSignal = false;
  const onSignal = (sig) => {
    if (handlingSignal) return;
    handlingSignal = true;
    runCleanupsSync();
    sweep();
    process.kill(process.pid, sig);
  };
  for (const sig of ["SIGINT", "SIGTERM", "SIGHUP"]) process.once(sig, () => onSignal(sig));
  return {
    dir,
    track(cleanup) {
      cleanups.add(cleanup);
      return () => cleanups.delete(cleanup);
    },
    async release() {
      cleanups.clear();
      if (released) return;
      released = true;
      await rm(dir, { recursive: true, force: true, maxRetries: 5, retryDelay: 100 }).catch(() => {});
    },
  };
}

/** Races `work()` against a hard timeout so caller `finally` blocks still clean up children. */
export async function withWatchdog(label, timeoutMs, work) {
  let timer;
  const deadline = new Promise((_, rej) => {
    timer = setTimeout(() => rej(Error(`${label} exceeded ${Math.round(timeoutMs / 1000)}s watchdog`)), timeoutMs);
    timer.unref();
  });
  try {
    return await Promise.race([work(), deadline]);
  } finally {
    clearTimeout(timer);
  }
}

export async function startDev(deps, runDir, tag, { mode, mapRel, playtest = false, scratch = null }) {
  const apiKeys = join(runDir, `keys-${tag}.txt`);
  const apiSecret = deps.writeDevApiKeys(apiKeys, "k", ["read", "ledger"]);
  const auditDir = join(runDir, `audit-${tag}`);
  await mkdir(auditDir, { recursive: true });
  const env = { ...process.env, LUNATIC_PACK: deps.PACK };
  delete env.CARGO_TARGET_DIR;
  const child = deps.spawnDevLauncher(
    [
      playtest ? "--playtest" : "--development-http",
      "--bind", "127.0.0.1:0", "--no-open", "--no-build",
      "--mode", mode, "--map", join(deps.PACK, mapRel),
      "--web", deps.PACK_WEB, "--audit-dir", auditDir, "--api-keys", apiKeys,
    ],
    { cwd: deps.ENGINE, env },
  );
  const untrack = scratch?.track(() => deps.requestStop(child)) ?? (() => {});
  let buf = "";
  try {
    const origins = await new Promise((res, rej) => {
      const timer = setTimeout(() => rej(Error(`xtask dev (${tag}) timeout:\n${buf}`)), deps.LAUNCHER_READY_MS);
      const onData = (chunk) => {
        buf += chunk.toString();
        const mo = buf.match(deps.OPEN_LINE);
        const ma = buf.match(deps.API_LINE);
        if (mo && ma) { clearTimeout(timer); res({ gatewayOrigin: mo[1], apiOrigin: ma[1] }); }
      };
      child.stdout.on("data", onData);
      child.stderr.on("data", onData);
      child.once("exit", (code) => { clearTimeout(timer); rej(Error(`xtask dev (${tag}) exited ${code}:\n${buf}`)); });
    });
    return { child, untrack, apiSecret, ...origins };
  } catch (err) {
    untrack();
    await deps.stopChild(child).catch(() => {});
    throw err;
  }
}

/** Fetches all ledger rows after `since`, following the 512-row page cap. */
export async function fetchLedger(apiOrigin, secret, since = 0) {
  const rows = [];
  let cursor = since;
  for (;;) {
    const res = await fetch(`${apiOrigin}/ledger?since=${cursor}`, {
      headers: { authorization: `Bearer ${secret}` },
      signal: AbortSignal.timeout(3000),
    });
    if (!res.ok) throw Error(`GET ${apiOrigin}/ledger answered HTTP ${res.status}`);
    const page = await res.json();
    if (!Array.isArray(page) || page.length === 0) return rows;
    rows.push(...page);
    cursor = page.at(-1).seq;
    if (page.length < 512) return rows;
  }
}

export async function ledgerCursor(apiOrigin, secret) {
  const rows = await fetchLedger(apiOrigin, secret, 0);
  return rows.at(-1)?.seq ?? 0;
}

export async function fetchStatus(apiOrigin) {
  const res = await fetch(`${apiOrigin}/status`, { signal: AbortSignal.timeout(3000) });
  if (!res.ok) throw Error(`GET ${apiOrigin}/status answered HTTP ${res.status}`);
  return res.json();
}

export async function waitForLedger(apiOrigin, secret, since, predicate, label, timeoutMs = 15_000) {
  let rows = [];
  for (const end = Date.now() + timeoutMs; Date.now() < end; await delay(80)) {
    rows = await fetchLedger(apiOrigin, secret, since);
    if (predicate(rows)) return rows;
  }
  throw Error(`timed out waiting for ${label}; last rows=${JSON.stringify(rows.slice(-8))}`);
}

export async function waitForStatus(apiOrigin, predicate, label, timeoutMs = 15_000) {
  let last = null;
  for (const end = Date.now() + timeoutMs; Date.now() < end; await delay(80)) {
    last = await fetchStatus(apiOrigin);
    if (predicate(last)) return last;
  }
  throw Error(`timed out waiting for ${label}; last status=${JSON.stringify(last)}`);
}

export async function waitForState(deps, apiOrigin, secret, predicate, label, timeoutMs = 15_000) {
  let last = null;
  for (const end = Date.now() + timeoutMs; Date.now() < end; await delay(80)) {
    last = await deps.fetchState(apiOrigin, secret);
    if (predicate(last)) return last;
  }
  throw Error(`timed out waiting for ${label}; last sessions=${JSON.stringify(last?.sessions ?? null)}`);
}

// Favicon and the optional label index may legitimately 404; every other
// status, a label-index network failure, and non-404 log errors still fail.
export function probeErrorSuppressed({ url, status = null, failed = false, logText = "" }) {
  const kind = typeof url === "string"
    ? /^https?:\/\/[^/]+\/(favicon\.ico)(?:$|\?)/.exec(url)?.[1]
      ?? (/^https?:\/\/[^/]+\/(ui\/label-index\.json)(?:$|\?)/.test(url) ? "label-index" : null)
    : null;
  if (!kind) return false;
  if (failed) return kind === "favicon.ico";
  if (status !== null) return status === 404;
  return /\b404\b/.test(logText);
}

export async function openGui(deps, chrome, { gatewayOrigin, apiOrigin, apiSecret }, { width = 1280, height = 800 } = {}) {
  const errors = [];
  const warnings = [];
  const byExceptionId = new Map();
  const requestUrls = new Map();
  const cdp = await deps.Cdp.tab(chrome.endpoint, { timeout: 15_000 });
  // An occluded macOS tab can receive keys while animation frames stay suspended.
  await cdp.call("Page.bringToFront");
  await cdp.call("Emulation.setFocusEmulationEnabled", { enabled: true });
  await cdp.call("Network.enable");
  await cdp.call("Log.enable");
  await cdp.call("Emulation.setDeviceMetricsOverride", { width, height, deviceScaleFactor: 1, mobile: false });
  cdp.listeners.add((msg) => {
    const params = msg.params ?? {};
    if (msg.method === "Runtime.exceptionThrown") {
      const d = params.exceptionDetails ?? {};
      const text = d.exception?.description ?? d.text ?? "uncaught exception";
      errors.push(text);
      if (d.exceptionId !== undefined) byExceptionId.set(d.exceptionId, text);
    } else if (msg.method === "Runtime.exceptionRevoked") {
      const revoked = byExceptionId.get(params.exceptionId);
      byExceptionId.delete(params.exceptionId);
      const at = errors.indexOf(revoked);
      if (at >= 0) errors.splice(at, 1);
    } else if (msg.method === "Runtime.consoleAPICalled") {
      const txt = (params.args ?? []).map((a) => a.value ?? a.description ?? "").join(" ");
      if (params.type === "error") errors.push(txt);
      else if (params.type === "warning" && !BENIGN_CONSOLE.test(txt)) warnings.push(txt);
    } else if (msg.method === "Network.requestWillBeSent") {
      if (params.requestId && params.request?.url) requestUrls.set(params.requestId, params.request.url);
    } else if (msg.method === "Network.responseReceived") {
      const url = params.response?.url ?? requestUrls.get(params.requestId) ?? "";
      const status = params.response?.status ?? 0;
      if (status >= 400 && !probeErrorSuppressed({ url, status })) errors.push(`HTTP ${status} ${url}`);
    } else if (msg.method === "Network.loadingFailed") {
      const url = requestUrls.get(params.requestId) ?? "";
      if (!params.canceled && !probeErrorSuppressed({ url, failed: true })) {
        errors.push(`network load failed (${params.errorText ?? "unknown"}) ${url}`);
      }
    } else if (msg.method === "Log.entryAdded") {
      const entry = params.entry ?? {};
      if (entry.level === "error" && !probeErrorSuppressed({ url: entry.url, logText: entry.text ?? "" })) {
        errors.push(`browser log error: ${entry.text ?? ""} ${entry.url ?? ""}`.trim());
      }
    }
  });
  await cdp.call("Page.addScriptToEvaluateOnNewDocument", {
    source: `(() => {
      let seq = 0;
      const push = (list, value) => {
        list.push({ seq: ++seq, value });
        if (list.length > 256) list.shift();
      };
      globalThis.__snapSeq = () => seq;
      globalThis.__prepSnapshots = [];
      globalThis.__roundSnapshots = [];
      globalThis.__staffSnapshots = [];
      globalThis.__staffViewSnapshots = [];
      globalThis.__inventorySnapshots = [];
      const orig = Worker.prototype.postMessage;
      Worker.prototype.postMessage = function(msg, ...rest) {
        if (typeof msg === "string" && msg.includes("view_json")) {
          try {
            const req = JSON.parse(msg);
            if (typeof req?.view_json === "string") {
              const st = JSON.parse(req.view_json)?.state;
              if (st?.preparation?.draft) push(globalThis.__prepSnapshots, st.preparation);
              if (st?.round) push(globalThis.__roundSnapshots, st.round);
              if (st?.staff) push(globalThis.__staffSnapshots, st.staff);
              if (typeof st?.staff_view === "boolean") push(globalThis.__staffViewSnapshots, st.staff_view);
              if (st?.inventory) push(globalThis.__inventorySnapshots, st.inventory);
            }
          } catch {}
        }
        return orig.call(this, msg, ...rest);
      };
    })()`,
  });
  await cdp.call("Page.navigate", { url: `${gatewayOrigin}/?join&session-trace` });
  await deps.joinFromTitle(cdp, apiOrigin, apiSecret);
  await waitForBoxKey(deps, cdp, /./, "the first pack layout");
  return { cdp, errors, warnings };
}

export async function snapshotSeq(cdp) {
  return (await cdp.evaluate("typeof globalThis.__snapSeq === 'function' ? globalThis.__snapSeq() : 0")) ?? 0;
}

export async function waitForSnapshotSince(cdp, globalName, afterSeq, predicate, label, timeoutMs = 15_000) {
  let last = null;
  for (const end = Date.now() + timeoutMs; Date.now() < end; await delay(80)) {
    const snaps = await cdp.evaluate(`globalThis.${globalName} ?? []`);
    last = snaps.at(-1)?.value ?? null;
    for (let i = snaps.length - 1; i >= 0; i--) {
      if (snaps[i].seq > afterSeq && predicate(snaps[i].value)) return snaps[i].value;
    }
  }
  throw Error(`timed out waiting for ${label}; last ${globalName}=${JSON.stringify(last)}`);
}

export async function readBoxRect(deps, cdp, pattern) {
  const snapshot = await deps.packGeometry(cdp);
  if (!snapshot?.rects) return null;
  const boxes = JSON.parse(snapshot.rects)?.boxes ?? {};
  const hit = Object.entries(boxes).find(([k, b]) => pattern.test(k) && b.w > 0 && b.h > 0);
  if (!hit) return null;
  return { key: hit[0], box: hit[1], serial: snapshot.serial };
}

export async function waitForBoxKey(deps, cdp, pattern, label, timeoutMs = 15_000) {
  let lastKeys = [];
  for (const end = Date.now() + timeoutMs; Date.now() < end; await delay(80)) {
    const snapshot = await deps.packGeometry(cdp);
    const boxes = snapshot?.rects ? JSON.parse(snapshot.rects)?.boxes ?? {} : {};
    lastKeys = Object.keys(boxes);
    const hit = Object.entries(boxes).find(([k, b]) => pattern.test(k) && b.w > 0 && b.h > 0);
    if (hit) return { key: hit[0], box: hit[1], serial: snapshot.serial };
  }
  throw Error(`timed out waiting for ${label}; keys=${JSON.stringify(lastKeys.slice(0, 30))}`);
}

export async function waitForBoxGone(deps, cdp, pattern, label, timeoutMs = 15_000) {
  for (const end = Date.now() + timeoutMs; Date.now() < end; await delay(80)) {
    const snapshot = await deps.packGeometry(cdp);
    const boxes = snapshot?.rects ? JSON.parse(snapshot.rects)?.boxes ?? {} : {};
    const hit = Object.entries(boxes).find(([k, b]) => pattern.test(k) && b.w > 0 && b.h > 0);
    if (!hit) return;
  }
  throw Error(`timed out waiting for ${label} to disappear`);
}

export async function waitForControl(deps, cdp, pattern, label, timeoutMs = 15_000, afterSerial = null) {
  const seen = { snapshot: null };
  const hit = await deps.waitForLaidControl(cdp, pattern, seen, timeoutMs, afterSerial);
  if (!hit) {
    const keys = seen.snapshot?.rects ? Object.keys(JSON.parse(seen.snapshot.rects)?.boxes ?? {}) : [];
    throw Error(`timed out waiting for laid control ${label}; keys=${JSON.stringify(keys.slice(0, 30))}`);
  }
  return hit;
}

export async function typeKeyDown(cdp, text) {
  for (const ch of text) {
    const upper = ch.toUpperCase();
    const isDigit = /^[0-9]$/.test(ch);
    const code = ch === " " ? "Space" : isDigit ? `Digit${ch}` : `Key${upper}`;
    const keyCode = ch === " " ? 32 : upper.charCodeAt(0);
    await cdp.call("Input.dispatchKeyEvent", {
      type: "keyDown", code, key: ch, windowsVirtualKeyCode: keyCode, nativeVirtualKeyCode: keyCode,
      text: ch, unmodifiedText: ch,
    });
    await delay(10);
    await cdp.call("Input.dispatchKeyEvent", {
      type: "keyUp", code, key: ch, windowsVirtualKeyCode: keyCode, nativeVirtualKeyCode: keyCode,
    });
    await delay(15);
  }
}

/** Real pointer drag from `from` to `to` with held primary button (`buttons: 1`). */
export async function dragBetween(cdp, from, to, steps = 10) {
  await cdp.call("Input.dispatchMouseEvent", { type: "mouseMoved", x: from.x, y: from.y, button: "none", buttons: 0 });
  await delay(40);
  await cdp.call("Input.dispatchMouseEvent", { type: "mousePressed", x: from.x, y: from.y, button: "left", buttons: 1, clickCount: 1 });
  await delay(50);
  for (let step = 1; step <= steps; step++) {
    const t = step / steps;
    const x = Math.round(from.x + (to.x - from.x) * t);
    const y = Math.round(from.y + (to.y - from.y) * t);
    await cdp.call("Input.dispatchMouseEvent", { type: "mouseMoved", x, y, button: "left", buttons: 1 });
    await delay(25);
  }
  await delay(60);
  await cdp.call("Input.dispatchMouseEvent", { type: "mouseReleased", x: to.x, y: to.y, button: "left", buttons: 0, clickCount: 1 });
  await delay(40);
}

export async function readUiFocus(cdp) {
  return cdp.evaluate("globalThis.__liveClient?.uiFocus?.() ?? null");
}

export async function openSystemMenu(deps, cdp, timeoutMs = 8_000) {
  await deps.tapKey(cdp, ESCAPE_KEY);
  for (const end = Date.now() + timeoutMs; Date.now() < end; await delay(60)) {
    const focus = await readUiFocus(cdp);
    const snap = await deps.packGeometry(cdp);
    const boxCount = snap?.rects ? Object.values(JSON.parse(snap.rects)?.boxes ?? {}).filter((b) => b.w > 0 && b.h > 0).length : -1;
    if (focus?.focused === "menu/back" && boxCount === 0) return focus;
  }
  throw Error(`Escape did not open trusted system menu; uiFocus=${JSON.stringify(await readUiFocus(cdp))}`);
}

export async function stepMenuFocusTo(deps, cdp, targetId, { backward = true, maxSteps = 60 } = {}) {
  let focused = (await readUiFocus(cdp))?.focused ?? null;
  const visited = [focused];
  for (let step = 0; step < maxSteps; step++) {
    if (focused === targetId) return visited;
    await deps.tapKey(cdp, deps.TAB_KEY, backward ? deps.CDP_SHIFT : 0);
    let next = focused;
    for (const end = Date.now() + 2_000; Date.now() < end; await delay(40)) {
      next = (await readUiFocus(cdp))?.focused ?? null;
      if (next !== focused) break;
    }
    focused = next;
    visited.push(focused);
    if (focused === targetId) return visited;
    if (visited.length > 1 && focused === visited[0]) break;
  }
  throw Error(`menu focus did not reach ${targetId}; visited=${JSON.stringify(visited)}`);
}

export function assertCleanConsole(tab, label) {
  assert.deepEqual(tab.errors, [], `${label}: unexpected console errors: ${JSON.stringify(tab.errors)}`);
  const refusals = tab.warnings.filter((w) => /package action refused/.test(w));
  assert.deepEqual(refusals, [], `${label}: unexpected package action refusals: ${JSON.stringify(refusals)}`);
}
