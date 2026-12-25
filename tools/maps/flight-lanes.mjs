// Which tiles, and how high, a ship passes on its way from and to a pad, read
// from content/regions/motions.ron. Two ships whose lanes meet can touch in
// the air, and both pictures then freeze (the engine's chart drive).
import { readFileSync } from "node:fs";

const HULL_LEVELS = 2;
const STEP_TILES = 0.5;

/** The two paths every flight is made of, as frames of tiles and levels. */
export function flightPaths(file) {
  const source = readFileSync(file, "utf8");
  return ["takeoff", "landing"].map((key) => {
    const block = new RegExp(`key: "${key}", frames: \\[([\\s\\S]*?)\\n\\s*\\]`).exec(source);
    if (!block) throw Error(`${file} has no path "${key}"`);
    const frame = /dx: ([-\d.]+), dy: ([-\d.]+), height: ([-\d.]+)/g;
    const frames = [...block[1].matchAll(frame)].map(([, dx, dy, height]) => ({ dx: +dx, dy: +dy, height: +height }));
    if (frames.length < 2) throw Error(`${file}: "${key}" has ${frames.length} frames`);
    return frames;
  });
}

/** Every tile a pad's flights cover, with the levels between which a hull may be there. */
export function lane(pad, paths) {
  const covered = new Map();
  const half = (pad.width - 1) / 2;
  const mark = ({ dx, dy, height }) => {
    for (let across = -half; across <= half; across++) {
      for (let along = 0; along < pad.height; along++) {
        let [x, y] = [across + dx, along + dy];
        for (let turn = 0; turn < pad.turns; turn++) [x, y] = [-y, x];
        const key = `${Math.round(pad.x + x)},${Math.round(pad.y + y)}`;
        const at = covered.get(key) ?? { low: Infinity, high: -Infinity };
        at.low = Math.min(at.low, pad.z + height);
        at.high = Math.max(at.high, pad.z + height + HULL_LEVELS);
        covered.set(key, at);
      }
    }
  };
  for (const frames of paths) {
    for (let index = 1; index < frames.length; index++) {
      const [from, to] = [frames[index - 1], frames[index]];
      const steps = Math.max(1, Math.ceil(Math.hypot(to.dx - from.dx, to.dy - from.dy) / STEP_TILES));
      for (let step = 0; step <= steps; step++) {
        const part = (key) => from[key] + ((to[key] - from[key]) * step) / steps;
        mark({ dx: part("dx"), dy: part("dy"), height: part("height") });
      }
    }
  }
  return covered;
}

/** Each pair of pads of two services where some moment of one's flights could touch some moment of the other's. */
export function crossings(pads, paths) {
  const lanes = pads.map((pad) => lane(pad, paths));
  const found = [];
  for (let a = 0; a < pads.length; a++) {
    for (let b = a + 1; b < pads.length; b++) {
      if (pads[a].service === pads[b].service) continue;
      const shared = [...lanes[a]].filter(([key, at]) => {
        const other = lanes[b].get(key);
        return other && at.low < other.high && other.low < at.high;
      });
      if (shared.length > 0) found.push({ pads: [pads[a].site, pads[b].site], tiles: shared.length, at: shared[0][0] });
    }
  }
  return found;
}
