// A roleless participant operates a disposable pack's ordinary script document.
import assert from "node:assert/strict";
import { copyFile, cp, mkdir, readFile, writeFile } from "node:fs/promises";
import { basename, join, resolve } from "node:path";

import { delay, dragBetween, ledgerCursor, waitForLedger, waitForBoxGone, waitForControl } from "./harness.mjs";

export async function prepareConsole(pack, dir) {
  const root = resolve(dir, "console-pack");
  await mkdir(root);
  const skip = new Set(["node_modules", "fixtures", "fixture-cases", "fixture-cases.json"]);
  for (const name of [".luaurc", "mod.toml", "modlist.toml", "assets", "content", "locale", "server_locale", "reference", "ui"]) {
    await cp(join(pack, name), join(root, name), {
      recursive: true,
      // content/fixtures contains real prototypes. Only UI fixtures are optional.
      filter: path => name !== "ui" || !skip.has(basename(path)),
    });
  }
  await mkdir(join(root, "maps"));
  async function patch(name, edits) {
    const file = join(root, name);
    let text = await readFile(file, "utf8");
    for (const [before, after] of edits) {
      assert.equal(text.split(before).length, 2, `expected one ${before} in ${name}`);
      text = text.replace(before, after);
    }
    await writeFile(file, text);
  }
  await patch("mod.toml", [["native_edges = [", 'native_edges = [\n    "camera.command",']]);
  await patch("content/gamemodes/free_build.luau", [
    ['bodies = "connection"', 'bodies = "persistent"'],
    ['local observe = require("@lib/observation/observe")\n', ""],
    ["    observe.install(behavior)\n", ""],
  ]);
  await patch("content/bodies/android.luau", [
    ['lens = "sensor",', 'lens = "sensor",\n    visible_to = { "organic" },'],
  ]);
  await copyFile(new URL("./perspectives-join.luau", import.meta.url), join(root, "content/lib/rounds/playtest_entry.luau"));
  return root;
}

const feed = key => new RegExp(`/watch-view/${key}$`);
const keys = ["eyes", "left", "right", "silent"];
const action = /\/doc\/[^/]+\/[^/]+\/action\/0$/;

// Sample all four interiors from one compositor frame. Ignore the two-pixel rim.
function sample(image, rect) {
  const width = rect.width - 4, height = rect.height - 4;
  const originX = Math.round(rect.x) + 2, originY = Math.round(rect.y) + 2;
  assert.ok(originX >= 0 && originY >= 0 && originX + width <= image.width && originY + height <= image.height);
  const pixels = new Uint8Array(width * height * 4);
  let bright = 0, color = 0, westFloor = 0;
  for (let y = 0; y < height; y++) {
    const row = 4 * ((originY + y) * image.width + originX);
    pixels.set(image.rgba.subarray(row, row + 4 * width), 4 * y * width);
    for (let x = 0; x < width; x++) {
      const i = row + 4 * x;
      const r = image.rgba[i], g = image.rgba[i + 1], b = image.rgba[i + 2];
      if (Math.max(r, g, b) - Math.min(r, g, b) > 3) color++;
      if (g > 45) {
        bright++;
        // Only the far work area has floor six tiles west of center.
        if (Math.abs(x - width / 2 + 192) < 16 && Math.abs(y - height / 2) < 16) westFloor++;
      }
    }
  }
  return { width, height, pixels, bright, color, westFloor };
}

function differences(a, b, subjectOnly = false) {
  assert.equal(a.width, b.width);
  assert.equal(a.height, b.height);
  let changed = 0;
  for (let i = 0; i < a.pixels.length; i += 4) {
    // The shell stands one tile north of the spawn, centered in the view.
    if (subjectOnly) {
      const x = (i / 4) % a.width, y = Math.floor(i / 4 / a.width);
      if (Math.abs(x - a.width / 2) > 16 || Math.abs(y - a.height / 2 + 32) > 16) continue;
    }
    for (let c = i; c < i + 3; c++) {
      if (Math.abs(a.pixels[c] - b.pixels[c]) > 10) {
        changed++;
        break;
      }
    }
  }
  return changed;
}

async function until(label, read) {
  for (const end = Date.now() + 8000; Date.now() < end; await delay(100)) {
    const result = await read();
    if (result) return result;
  }
  throw Error(`timed out waiting for ${label}`);
}

export async function exerciseConsole({ deps, tab, srv, evidence, decode, soundFrames, controlRect, picture }) {
  const { cdp } = tab;
  const rect = key => controlRect(cdp, feed(key));
  const control = pattern => waitForControl(deps, cdp, pattern, String(pattern));
  async function press() {
    const { x, y } = await control(action);
    const seq = await ledgerCursor(srv.apiOrigin, srv.apiSecret);
    await deps.clickAt(cdp, x, y);
    await waitForLedger(srv.apiOrigin, srv.apiSecret, seq, rows => {
      const error = rows.find(row => row.event === "script_error");
      if (error) throw Error(error.why);
      return rows.some(row => row.event === "participant_ui_action" && row.channel === "perspectives");
    }, "camera console action");
  }
  async function observer() {
    const { sessions } = await deps.fetchState(srv.apiOrigin, srv.apiSecret);
    assert.deepEqual(sessions.map(s => s.entity), [0], "console must have no body");
  }
  async function save(name, png) {
    await writeFile(join(evidence, `console-${name}.png`), png);
  }

  const frames = await Promise.all(["crowbar_pickup", "wrench_pickup", "screwdriver_pickup"].map(name => soundFrames(name)));
  assert.equal(new Set(frames).size, 3, "console cues must have distinct lengths");
  const [crowbar, wrench, screwdriver] = frames;
  // Keep the advancing script button in the open space above chat.
  const title = await control(/\/doc\/[^/]+\/[^/]+#title$/);
  await observer();
  await dragBetween(cdp, title, { x: 210, y: 80 });
  await until("console clear of camera windows", async () => (await control(action)).x < 430);
  await press();
  const initial = {};
  for (const key of keys) {
    initial[key] = await rect(key);
    const { width, height } = initial[key];
    assert.deepEqual([width, height], [484, 369], key);
  }
  const near = await until("four painted cameras", async () => {
    const png = await picture(cdp);
    const image = decode(png);
    const views = Object.fromEntries(keys.map(key => [key, sample(image, initial[key])]));
    if (keys.some(key => views[key].bright < 250)) return;
    await save("open", png);
    return views;
  });
  await observer();
  assert.equal(near.right.westFloor, 0);
  assert.ok(near.silent.westFloor > 250);
  assert.ok(near.left.color > 25, "monitor lost color");
  assert.equal(near.silent.color, 0, "security feed must be monochrome");
  assert.equal(differences(near.left, near.right), 0, "coincident monitors disagree");
  const shell = differences(near.eyes, near.left, true);
  assert.ok(shell > 40 && differences(near.eyes, near.left) - shell < 10, "expected lens differences only at the shell");

  const cursor = await cdp.evaluate("__perspectiveTrace.starts.length");
  async function heard() {
    const starts = await cdp.evaluate(`__perspectiveTrace.starts.slice(${cursor})`);
    return starts.filter(a => frames.includes(a.samples));
  }
  await press();
  await until("wrench at both monitors", async () => (await heard()).some(a => a.samples === wrench));
  await until("organic view clears to the original monitor floor after shell removal", async () => {
    const png = await picture(cdp);
    const image = decode(png);
    const empty = sample(image, initial.eyes);
    if (differences(near.eyes, empty, true) <= 40 || differences(near.left, empty, true) >= 10) return;
    assert.ok(differences(sample(image, initial.left), empty, true) < 10, "empty shell tiles disagree");
    await save("empty", png);
    return true;
  });

  // Shrink first so a substantial move can stay clear of the other feeds.
  const grip = await control(/\/watch\/left#grip-se$/);
  await dragBetween(cdp, grip, { x: grip.x - 100, y: grip.y - 96 });
  const small = await until("smaller west monitor", async () => {
    const box = await rect("left");
    return box.width < initial.left.width - 60 && box.height < initial.left.height - 60 && box;
  });
  const bar = await control(/\/watch\/left#title$/);
  await dragBetween(cdp, bar, { x: bar.x + 65, y: bar.y + 60 });
  const moved = await until("moved west monitor", async () => {
    const box = await rect("left");
    return box.x > small.x + 45 && box.y > small.y + 40 && box;
  });
  assert.deepEqual([moved.width, moved.height], [small.width, small.height]);
  for (const key of ["eyes", "right", "silent"]) assert.deepEqual(await rect(key), initial[key], key);
  const arranged = await picture(cdp);
  await save("arranged", arranged);
  assert.ok(sample(decode(arranged), moved).bright > 250);
  assert.deepEqual((await heard()).map(a => a.samples), [wrench], `duplicate pickup or audible security cue (${crowbar})`);

  await press();
  await until("east monitor at distant light", async () => {
    const png = await picture(cdp);
    const image = decode(png);
    const right = sample(image, initial.right);
    if (right.westFloor < 250 || right.color <= 25 || differences(near.right, right) < 250) return;
    await save("retarget", png);
    return true;
  });
  assert.deepEqual((await heard()).map(a => a.samples), [wrench], "unexpected playback during retarget");
  await press();
  await waitForBoxGone(deps, cdp, feed("eyes"), "organic camera");
  async function checkPair() {
    const starts = await heard();
    const pair = starts.slice(1).map(a => a.samples);
    if (!pair.includes(wrench) || !pair.includes(screwdriver)) return;
    assert.deepEqual(pair.sort(), [wrench, screwdriver].sort(), "expected one start per listening site");
    assert.ok(starts.every(a => a.peak > 0 && a.context === "running"));
    return starts;
  }
  await until("near wrench and distant screwdriver together", checkPair);
  for (const key of ["left", "right", "silent"]) {
    assert.deepEqual(await rect(key), key === "left" ? moved : initial[key], key);
  }
  await observer();
  await save("retired", await picture(cdp));
  await delay(500);
  const starts = await checkPair();
  assert.ok(starts, "missing playback after idle");
  console.log("Console", {
    matchingPixels: near.left.width * near.left.height,
    organicOnly: shell,
    securityColorPixels: near.silent.color,
    initial: initial.left, moved, starts,
  });
}
