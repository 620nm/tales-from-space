import { Viewport, camerasFromView, type UiNode } from "@lunatic/ui";
import type { GameplayView } from "../model";
import { speechOverlays } from "../voice";
import { panel } from "../view";

const width = 240;
const height = 180;
const gap = 12;

/** Only the initial positions follow roster order. The host retains each
 *  window's geometry by camera key across moves, relabels and withdrawals. */
export function cameraViews(view: GameplayView): UiNode[] {
  const nodes: UiNode[] = [];
  camerasFromView(view).forEach(({ key, label }, index) => {
    const id = `watch/${key}`;
    const source = `watch-origin/${key}`;
    // Start in two rows below the status line, clear of chat and hands.
    nodes.push(panel(source, [], {
      cls: ["hudgroup"],
      style: {
        position: "absolute", width: 1, height: 1,
        right: gap + width - 1 + Math.floor(index / 2) * (width + gap),
        top: 44 + (index % 2) * (height + gap),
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
