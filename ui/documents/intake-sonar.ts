import { Bitmap, type UiNode } from "@lunatic/ui";
import { sonarPalette } from "../theme/tokens";

const TILES = 11;
const CELL = 8;
const SIZE = TILES * CELL;
const CENTER = (SIZE - 1) / 2;
const BAYER = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5];

let cached: { echo: string; service: number; pixels: string } | undefined;

export function sonarImage(id: string, echo: string, service: number): UiNode {
  if (!cached || cached.echo !== echo || cached.service !== service) {
    cached = { echo, service, pixels: raster(echo, service) };
  }
  return Bitmap({
    id, width: SIZE, height: SIZE, palette: sonarPalette, pixels: cached.pixels,
    style: { width: SIZE * 3, height: SIZE * 3 },
  });
}

function selected(dx: number, dy: number, service: number): boolean {
  if (service === 9) return Math.max(Math.abs(dx), Math.abs(dy)) <= 1;
  return Math.abs(dx) + Math.abs(dy) <= (service === 5 ? 1 : 0);
}

function raster(echo: string, service: number): string {
  const pixels: string[] = [];
  for (let row = 0; row < TILES; row++) {
    for (let col = 0; col < TILES; col++) {
      const i = row * TILES + col;
      const tile = echo[i];
      const dx = col - 5;
      const dy = row - 5;
      const active = selected(dx, dy, service);
      const left = active && !selected(dx - 1, dy, service);
      const right = active && !selected(dx + 1, dy, service);
      const top = active && !selected(dx, dy - 1, service);
      const bottom = active && !selected(dx, dy + 1, service);

      // Measure depth into a continuous wall from its receiver-facing edges.
      const faceX = dx > 0 ? echo[i - 1] !== "#" : dx < 0 && echo[i + 1] !== "#";
      const faceY = dy > 0 ? echo[i - TILES] !== "#" : dy < 0 && echo[i + TILES] !== "#";
      for (let v = 0; v < CELL; v++) {
        const y = row * CELL + v;
        for (let u = 0; u < CELL; u++) {
          const x = col * CELL + u;
          const offset = y * SIZE + x;
          if (tile !== "#" && tile !== "." && tile !== "~") {
            pixels[offset] = "0";
            continue;
          }
          const edgeX = (left && u === 0) || (right && u === CELL - 1);
          const edgeY = (top && v === 0) || (bottom && v === CELL - 1);
          if (edgeX || edgeY) {
            const along = edgeX ? v : u;
            pixels[offset] = along < 2 || along >= CELL - 2 ? "7" : "4";
            continue;
          }
          const depth = Math.min(faceX ? (dx > 0 ? u : CELL - 1 - u) : CELL,
            faceY ? (dy > 0 ? v : CELL - 1 - v) : CELL);
          pixels[offset] = sample(x, y, tile, depth);
        }
      }
    }
  }
  return pixels.join("");
}

function sample(x: number, y: number, tile: string, depth: number): string {
  const dx = x - CENTER;
  const dy = y - CENTER;
  const r = Math.sqrt(dx * dx + dy * dy);
  if (r < 1) return "7";
  if (r < 2) return "0";

  // A fixed grain field keeps backscatter still across document refreshes.
  const grain = ((x * 1597 + y * 3137 + x * y * 37) ^ (x * 73 + y * 239)) & 255;
  const threshold = BAYER[(y & 3) * 4 + (x & 3)]!;
  let strength = tile === "." ? 2.6 : 0.65;
  if (tile === "#") strength = depth === 0 ? 7 : depth === 1 ? 5 : depth <= 3 ? 3 : 1;
  strength += grain / 128 - 1 - r / 58;
  if (grain > 246) strength += 1.4;

  // Thin range circles and the fading wake of a clockwise sweep.
  if ((r + 0.5) % 12 < 1) strength += 1.65;
  const beam = -dy - dx * 0.58;
  if (dx > 0 && beam >= 0 && beam < dx * 0.6) {
    strength += beam < 1 ? 2.3 : 1.2 - beam / (dx * 0.6);
  }
  return "01234567"[Math.max(0, Math.min(7, Math.floor(strength + threshold / 16)))]!;
}
