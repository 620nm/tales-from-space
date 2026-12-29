// Shared delivery.ron layered-background model, pixel matchers, and MP4 recorder
// for tools/backdrop-live.mjs. Pure JS math mirrors crates/lunatic-client/src/backdrop.rs.
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { mkdir, readFile, rm, writeFile } from "node:fs/promises";
import { join } from "node:path";

const LINEAR = Array.from({ length: 256 }, (_, byte) => {
  const c = byte / 255;
  return c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4;
});
const srgb = (c) => {
  const v = Math.max(0, Math.min(1, c));
  return 255 * (v <= 0.0031308 ? v * 12.92 : 1.055 * v ** (1 / 2.4) - 0.055);
};
const rounded = (v) => Number(v.toFixed(3));
const modEuclid = (a, b) => ((a % b) + b) % b;

function extractBlock(text, openIndex) {
  let depth = 0;
  const open = text[openIndex];
  const close = open === "[" ? "]" : "(";
  const endChar = open === "[" ? "]" : ")";
  for (let i = openIndex; i < text.length; i++) {
    const ch = text[i];
    if (ch === '"') {
      i++;
      while (i < text.length && text[i] !== '"') {
        if (text[i] === "\\") i++;
        i++;
      }
      continue;
    }
    if (ch === open) depth++;
    else if (ch === endChar) {
      depth--;
      if (depth === 0) return text.slice(openIndex + 1, i);
    }
    void close;
  }
  throw Error(`unclosed ${open} in delivery.ron`);
}

function namedSection(text, name, openChar) {
  const match = new RegExp(`\\b${name}:\\s*\\${openChar}`).exec(text);
  if (!match) return null;
  return extractBlock(text, match.index + match[0].length - 1);
}

function topLevelTuples(body) {
  const out = [];
  let depth = 0, start = -1;
  for (let i = 0; i < body.length; i++) {
    const ch = body[i];
    if (ch === '"') {
      i++;
      while (i < body.length && body[i] !== '"') {
        if (body[i] === "\\") i++;
        i++;
      }
      continue;
    }
    if (ch === "(") {
      if (depth === 0) start = i + 1;
      depth++;
    } else if (ch === ")") {
      depth--;
      if (depth === 0 && start >= 0) {
        out.push(body.slice(start, i));
        start = -1;
      }
    }
  }
  return out;
}

function parseLayer(text) {
  const image = /\bimage:\s*"([^"]+)"/.exec(text)?.[1];
  const size = /\bsize:\s*\((\d+),\s*(\d+)\)/.exec(text);
  const blend = /\bblend:\s*(Over|Add)/.exec(text)?.[1] ?? "Over";
  const tint = /\btint:\s*\((\d+),\s*(\d+),\s*(\d+),\s*(\d+)\)/.exec(text);
  const follow = Number(/\bfollow:\s*(-?[\d.]+)/.exec(text)?.[1] ?? 0);
  const drift = Number(/\bdrift:\s*(-?[\d.]+)/.exec(text)?.[1] ?? 0);
  const scroll = /\bscroll:\s*\((-?[\d.]+),\s*(-?[\d.]+)\)/.exec(text);
  const tiling = /\btiling:\s*(Repeat|Once)/.exec(text)?.[1] ?? "Repeat";
  assert.ok(image && size, `invalid background layer in delivery.ron: ${text}`);
  return {
    image,
    size: [Number(size[1]), Number(size[2])],
    blend,
    tint: tint ? [Number(tint[1]), Number(tint[2]), Number(tint[3]), Number(tint[4])] : [255, 255, 255, 255],
    follow,
    drift,
    scroll: scroll ? [Number(scroll[1]), Number(scroll[2])] : [0, 0],
    tiling,
  };
}

/** Parse atlas hashes and background image SHA-256 map from any delivery.ron text (raw or canonicalized). */
export function parseDeliveryShas(text) {
  const atlasSection = namedSection(text, "atlas", "[") ?? "";
  const atlasShas = new Set(Array.from(atlasSection.matchAll(/sha256:\s*"([0-9a-f]{64})"/g), (m) => m[1]));
  const imgSection = namedSection(text, "background_images", "[") ?? "";
  const bgMap = new Map(Array.from(
    imgSection.matchAll(/\("([^"]+)",\s*\([\s\S]*?sha256:\s*"([0-9a-f]{64})"[\s\S]*?ext:\s*"([A-Za-z0-9]+)"[\s\S]*?\)\)/g),
    (m) => [m[1], m[2]],
  ));
  return { atlasShas, bgMap };
}

/** Parse layered backgrounds, image SHA-256s, menu pin, and atlas page hashes from delivery.ron. */
export async function loadDeliveryBackdrops(web, decode) {
  const text = await readFile(join(web, "assets/delivery.ron"), "utf8");
  const atlasSection = namedSection(text, "atlas", "[") ?? "";
  const atlasShas = new Set(Array.from(atlasSection.matchAll(/sha256:\s*"([0-9a-f]{64})"/g), (m) => m[1]));

  const imgSection = namedSection(text, "background_images", "[") ?? "";
  const images = new Map();
  const bgShas = new Set();
  for (const m of imgSection.matchAll(/\("([^"]+)",\s*\([\s\S]*?sha256:\s*"([0-9a-f]{64})"[\s\S]*?ext:\s*"([A-Za-z0-9]+)"[\s\S]*?\)\)/g)) {
    const [, key, sha, ext] = m;
    const raw = await readFile(join(web, "assets/obj", `${sha}.${ext}`));
    images.set(key, { key, sha, ...decode(raw) });
    bgShas.add(sha);
  }

  const bgSection = namedSection(text, "backgrounds", "[") ?? "";
  const backgrounds = new Map();
  for (const entry of topLevelTuples(bgSection)) {
    const name = /\bname:\s*"([^"]+)"/.exec(entry)?.[1];
    assert.ok(name, `background missing name: ${entry}`);
    const layersBlock = namedSection(entry, "layers", "[") ?? "";
    const layers = topLevelTuples(layersBlock).map(parseLayer);
    backgrounds.set(name, { name, layers });
  }

  const menuMatch = /\bmenu_background:\s*Some\(\(([\s\S]*?)\)\)/.exec(text);
  let menuBackground = null;
  if (menuMatch) {
    const name = /\bname:\s*"([^"]+)"/.exec(menuMatch[1])?.[1];
    const drift = /\bdrift:\s*\((-?[\d.]+),\s*(-?[\d.]+)\)/.exec(menuMatch[1]);
    menuBackground = {
      name,
      drift: drift ? [Number(drift[1]), Number(drift[2])] : [0, 0],
    };
  }
  return { backgrounds, images, menuBackground, atlasShas, bgShas };
}

function snapAxis(raw, size, tiling, snap) {
  const aligned = tiling === "Repeat" ? modEuclid(raw, size) : raw;
  return Math.round(aligned * snap) / snap;
}

/** Composite one linear-sRGB pixel for `bg` at world tile coordinate `(wx, wy)`. */
export function sampleBackdropLinear(catalog, bgName, view, wx, wy) {
  const bg = catalog.backgrounds.get(bgName);
  assert.ok(bg, `missing background ${bgName} in delivery.ron`);
  let r = 0, g = 0, b = 0, a = 1;
  const tilePx = view.tilePx;
  const snap = view.snapScale ?? 1;
  for (const layer of bg.layers) {
    const img = catalog.images.get(layer.image);
    assert.ok(img, `missing layer image ${layer.image}`);
    const [tw, th] = layer.size;
    let ox = 0, oy = 0;
    if (!view.reducedMotion) {
      // Match Rust f32 -> f64 widening in crates/lunatic-client/src/backdrop.rs.
      const follow = Math.fround(layer.follow);
      const drift = Math.fround(layer.drift);
      const sx = Math.fround(layer.scroll[0]);
      const sy = Math.fround(layer.scroll[1]);
      const tileF = Math.fround(tilePx);
      const ex = Math.fround(view.eyeX);
      const ey = Math.fround(view.eyeY);
      const snapF = Math.fround(snap);
      ox = snapAxis(ex * follow - view.driftedX * tileF * drift - view.clockS * sx, tw, layer.tiling, snapF);
      oy = snapAxis(ey * follow - view.driftedY * tileF * drift - view.clockS * sy, th, layer.tiling, snapF);
    }
    const u = ((wx - view.anchorX) * tilePx + ox + 0.015625) / tw;
    const v = ((wy - view.anchorY) * tilePx + oy + 0.015625) / th;
    let pxX, pxY;
    if (layer.tiling === "Repeat") {
      pxX = Math.floor(modEuclid(u, 1) * tw);
      pxY = Math.floor(modEuclid(v, 1) * th);
    } else {
      if (u < 0 || u >= 1 || v < 0 || v >= 1) continue;
      pxX = Math.floor(u * tw);
      pxY = Math.floor(v * th);
    }
    const at = 4 * (pxY * img.width + pxX);
    const sr = LINEAR[img.rgba[at]] * LINEAR[layer.tint[0]];
    const sg = LINEAR[img.rgba[at + 1]] * LINEAR[layer.tint[1]];
    const sb = LINEAR[img.rgba[at + 2]] * LINEAR[layer.tint[2]];
    const sa = (img.rgba[at + 3] / 255) * (layer.tint[3] / 255);
    if (layer.blend === "Add") {
      r += sr * sa;
      g += sg * sa;
      b += sb * sa;
    } else {
      r = sr * sa + r * (1 - sa);
      g = sg * sa + g * (1 - sa);
      b = sb * sa + b * (1 - sa);
      a = sa + a * (1 - sa);
    }
  }
  return [Math.min(1, r), Math.min(1, g), Math.min(1, b)];
}

/** Sample interior pixels of a tile rectangle from a decoded screenshot. */
export function tileSamples(image, corner, span, worldTile, scale = 1, cam = null) {
  const left = Math.round(corner.x), top = Math.round(corner.y);
  assert.ok(left >= 0 && top >= 0 && left + span <= image.width && top + span <= image.height,
    `probe (${left},${top},${span}) outside viewport ${image.width}x${image.height}`);
  const samples = [];
  for (let y = Math.ceil(span / 8); y < (7 * span) / 8; y++) {
    const v = (y + 0.5) / span;
    if (Math.abs(v * 32 - Math.round(v * 32)) < 0.05) continue;
    for (let x = Math.ceil(span / 8); x < (7 * span) / 8; x++) {
      const u = (x + 0.5) / span;
      if (Math.abs(u * 32 - Math.round(u * 32)) < 0.05) continue;
      const px = left + x, py = top + y;
      const at = 4 * (py * image.width + px);
      const wx = cam ? cam.anchorX + (px + 0.5 - image.width / 2) / cam.ppt : worldTile.x + u * scale;
      const wy = cam ? cam.anchorY + (py + 0.5 - image.height / 2) / cam.ppt : worldTile.y + v * scale;
      samples.push({
        at: [px, py],
        wx,
        wy,
        rgb: image.rgba.subarray(at, at + 3),
      });
    }
  }
  assert.ok(samples.length >= 250, `only ${samples.length} interior probe pixels`);
  return samples;
}

/** Fit one neutral linear gain against predicted linear-sRGB values and compute RMS error. */
export function matchPredicted(samples, predictFn) {
  let dot = 0, energy = 0;
  const predictedList = samples.map((s) => predictFn(s));
  for (let i = 0; i < samples.length; i++) {
    const src = predictedList[i];
    const rgb = samples[i].rgb;
    for (let c = 0; c < 3; c++) {
      dot += src[c] * LINEAR[rgb[c]];
      energy += src[c] * src[c];
    }
  }
  const gain = energy > 0 ? dot / energy : 0;
  let error = 0, maxDiff = 0;
  for (let i = 0; i < samples.length; i++) {
    const src = predictedList[i];
    const rgb = samples[i].rgb;
    for (let c = 0; c < 3; c++) {
      const pred = srgb(src[c] * gain);
      const diff = rgb[c] - pred;
      error += diff * diff;
      if (Math.abs(diff) > maxDiff) maxDiff = Math.abs(diff);
    }
  }
  return {
    gain: rounded(gain),
    rms: rounded(Math.sqrt(error / (3 * samples.length))),
    maxDiff: rounded(maxDiff),
  };
}

/** Mean RGB and region changed-pixel count between two decoded screenshots. */
export function regionDiff(pngA, pngB, rect, decode, threshold = 2) {
  const a = decode(pngA), b = decode(pngB);
  const x0 = Math.max(0, Math.round(rect.x)), y0 = Math.max(0, Math.round(rect.y));
  const x1 = Math.min(a.width, b.width, Math.round(rect.x + rect.width));
  const y1 = Math.min(a.height, b.height, Math.round(rect.y + rect.height));
  let changed = 0, total = 0;
  for (let y = y0; y < y1; y++) {
    for (let x = x0; x < x1; x++) {
      const i = 4 * (y * a.width + x);
      total++;
      if (Math.abs(a.rgba[i] - b.rgba[i]) > threshold
        || Math.abs(a.rgba[i + 1] - b.rgba[i + 1]) > threshold
        || Math.abs(a.rgba[i + 2] - b.rgba[i + 2]) > threshold) changed++;
    }
  }
  return { changed, total };
}

/** Average warm orange excess (R - B) across a region for sunward gas verification. */
export function regionColorStats(png, rect, decode) {
  const img = decode(png);
  const x0 = Math.max(0, Math.round(rect.x)), y0 = Math.max(0, Math.round(rect.y));
  const x1 = Math.min(img.width, Math.round(rect.x + rect.width));
  const y1 = Math.min(img.height, Math.round(rect.y + rect.height));
  let rSum = 0, gSum = 0, bSum = 0, n = 0;
  for (let y = y0; y < y1; y++) {
    for (let x = x0; x < x1; x++) {
      const i = 4 * (y * img.width + x);
      rSum += img.rgba[i]; gSum += img.rgba[i + 1]; bSum += img.rgba[i + 2]; n++;
    }
  }
  const r = n ? rSum / n : 0, g = n ? gSum / n : 0, b = n ? bSum / n : 0;
  return { r: rounded(r), g: rounded(g), b: rounded(b), orangeExcess: rounded(r - b), pixels: n };
}

/** Records a PNG frame sequence and encodes H.264 MP4 via ffmpeg plus a keyframe PNG. */
export class VideoRecorder {
  constructor(outDir, name, scratchDir, fps = 10) {
    this.outDir = outDir;
    this.name = name;
    this.fps = fps;
    this.frameDir = outDir ? join(scratchDir, `frames-${name}`) : null;
    this.count = 0;
  }
  async start() {
    if (!this.frameDir) return;
    await mkdir(this.frameDir, { recursive: true });
    await mkdir(join(this.outDir, "frames"), { recursive: true });
  }
  async capture(png) {
    if (!this.frameDir) return;
    const file = join(this.frameDir, `frame-${String(this.count).padStart(4, "0")}.png`);
    await writeFile(file, png);
    if (this.count === 0) await writeFile(join(this.outDir, "frames", `${this.name}-start.png`), png);
    this.count++;
  }
  async finish(finalPng) {
    if (!this.frameDir || this.count === 0) return null;
    if (finalPng) await writeFile(join(this.outDir, "frames", `${this.name}-key.png`), finalPng);
    const outPath = join(this.outDir, `${this.name}.mp4`);
    await new Promise((resolve, reject) => {
      const proc = spawn("ffmpeg", [
        "-y", "-loglevel", "error",
        "-framerate", String(this.fps),
        "-i", join(this.frameDir, "frame-%04d.png"),
        "-vf", "scale=trunc(iw/2)*2:trunc(ih/2)*2",
        "-c:v", "libx264", "-preset", "fast", "-crf", "20",
        "-pix_fmt", "yuv420p", "-movflags", "+faststart",
        outPath,
      ], { stdio: ["ignore", "ignore", "pipe"] });
      let err = "";
      proc.stderr.on("data", (c) => { err += c.toString(); });
      proc.on("error", reject);
      proc.on("exit", (code) => code === 0 ? resolve() : reject(Error(`ffmpeg failed (${code}): ${err}`)));
    });
    await rm(this.frameDir, { recursive: true, force: true }).catch(() => {});
    return outPath;
  }
}
