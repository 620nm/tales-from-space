import { Viewport, camerasFromView, viewportFromView, type UiNode } from "@lunatic/ui";
import type { GameplayView } from "../model";
import { speechOverlays } from "../voice";
import { panel } from "../view";

const compact = { width: 240, height: 180 };
const gap = 12;
const originTop = 44;

function initialSize(view: GameplayView) {
  const viewport = viewportFromView(view);
  if (!viewport || view.state.identity?.you != null || view.state.staff_view || view.state.staff || view.state.remote?.active) {
    return compact;
  }

  // Leave the HUD's 420px chat column and its left inset. Each window
  // opens below a 1px source with an 8px host gap. Round both halves down
  // to even pixels so the second row fits without flipping above its source.
  const chatRight = gap + 420;
  const firstRow = originTop + 1 + 8;
  const width = Math.min(1600, 2 * Math.floor((viewport.width - chatRight - 3 * gap) / 4));
  const height = Math.min(1200, 2 * Math.floor((viewport.height - firstRow - 2 * gap) / 4));
  return width >= 360 && height >= 300 ? { width, height } : compact;
}

/** Only the initial positions follow roster order. The host retains each
 *  window's geometry by camera key across moves, relabels and withdrawals. */
export function cameraViews(view: GameplayView): UiNode[] {
  const nodes: UiNode[] = [];
  const cameras = camerasFromView(view);
  if (!cameras.length) return nodes;
  const { width, height } = initialSize(view);
  cameras.forEach(({ key, label }, index) => {
    const id = `watch/${key}`;
    const source = `watch-origin/${key}`;
    // Start in two rows below the status line, clear of chat and hands.
    nodes.push(panel(source, [], {
      cls: ["hudgroup"],
      style: {
        position: "absolute", width: 1, height: 1,
        right: gap + width - 1 + Math.floor(index / 2) * (width + gap),
        top: originTop + (index % 2) * (height + gap),
      },
    }));
    nodes.push({
      ...panel(id, [
        Viewport({
          id: `watch-view/${key}`, camera: key, label,
          style: { width: "100%", height: "100%" },
        }),
        ...speechOverlays(view.state.speech, { watch: key }),
      ], { cls: ["pane", "doc-pane"] }),
      window: { key: id, title: label, source, width, height, maximizable: true },
    });
  });
  return nodes;
}
