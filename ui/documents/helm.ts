// The helm of a ship (content/lib/shuttles/helm.luau). The direction comes from
// the movement keys; the panel has what they cannot say: up, down and stop.
import type { UiNode, ViewportMark } from "@lunatic/ui";
import { Choice, ChoiceGrid, LabeledList, Viewport } from "@lunatic/ui";
import type { DocumentIdentity, HelmState } from "../document-model";
import { documentAction } from "../document-action";
import { bind } from "../view";
import * as S from "../strings";
import { ink, red as danger, teal } from "../theme/tokens";

const ACTIONS = ["climb", "level", "descend", "stop", "land", "release"] as const;
const REASONS = ["ship", "wall", "roof", "edge", "power", "built", "cables", "ground", "other"];

const SITES = ["free", "edge", "roof", "rough", "void", "ship", "pad", "built", "cables", "other"];
const SIDES = ["bow", "stern", "port", "starboard", "middle"];

const MARKS = 32;
const EDGE = 0.125;

/** The ship as it would stand on the ground: a tint, a line round it, and in red
 *  what is in the way. Gray while nobody has looked at the ground. It pulses, so
 *  that nobody takes it for paint. */
function outline(state: HelmState): ViewportMark[] {
  // An empty list of a script arrives as an empty record.
  const deck = Array.isArray(state.deck) ? state.deck : [];
  const blocked = Array.isArray(state.blocked) ? state.blocked : [];
  const free = state.site === "free";
  const whole = state.site !== undefined && !free && blocked.length === 0;
  const color = free ? teal : state.site === undefined ? ink : danger;
  const level = state.ground_level ?? 0;
  const glow = state.beat ? 1 : 0.6;
  const tints = deck.map((area) => ({ ...area, level, color: whole ? danger : color === danger ? ink : color, opacity: (whole ? 0.35 : 0.15) * glow, fill: true }));
  const red = blocked.map((area) => ({ ...area, level, color: danger, opacity: 0.55 * glow, fill: true }));
  const line = (x: number, y: number, width: number, height: number): ViewportMark =>
    ({ x, y, width, height, level, color, opacity: state.beat ? 0.95 : 0.45, fill: true });
  const lines: ViewportMark[] = [];
  deck.forEach((area, i) => {
    const above = deck[i - 1];
    const right = area.x + area.width;
    const top = area.y;
    lines.push(line(area.x, top, EDGE, area.height), line(right - EDGE, top, EDGE, area.height));
    if (!above) lines.push(line(area.x, top, area.width, EDGE));
    else {
      const aboveRight = above.x + above.width;
      // The step between two rows belongs to the wider one.
      if (above.x !== area.x) {
        const y = area.x < above.x ? top : top - EDGE;
        lines.push(line(Math.min(area.x, above.x), y, Math.abs(area.x - above.x) + EDGE, EDGE));
      }
      if (aboveRight !== right) {
        const y = right > aboveRight ? top : top - EDGE;
        lines.push(line(Math.min(right, aboveRight) - EDGE, y, Math.abs(right - aboveRight) + EDGE, EDGE));
      }
    }
    if (i === deck.length - 1) lines.push(line(area.x, top + area.height - EDGE, area.width, EDGE));
  });
  return [...red, ...tints, ...lines].slice(0, MARKS);
}

export function helmBody(
  id: string,
  doc: DocumentIdentity,
  state: HelmState,
  active: boolean,
): UiNode[] {
  const climbing = state.climbing ?? 0;
  const chosen = { climb: climbing > 0, level: false, descend: climbing < 0, stop: false, land: false, release: false };
  const status = state.setting_down
    ? state.landing_seconds === undefined
      ? S.tfs("ui.helm.setting_down")
      : S.tfs("ui.helm.landing_in", { seconds: `${state.landing_seconds}` })
    : state.waits
      ? S.tfs("ui.helm.stopping")
      : state.reason && REASONS.includes(state.reason)
        ? S.tfs(`ui.helm.stopped_${state.reason}`)
        : S.tfs(state.speed ? "ui.helm.under_way" : "ui.helm.hovering");
  const site = state.site && SITES.includes(state.site) ? state.site : undefined;
  const side = site && state.site_side && SIDES.includes(state.site_side) ? state.site_side : undefined;
  const outside = state.camera
    ? [Viewport({
      id: `${id}/outside`,
      camera: state.camera,
      fit: true,
      marks: outline(state),
      label: S.tfs("ui.helm.outside"),
      // A camera sees 19 rows at most: 16 pixels each, and the border. Any less
      // and the picture changes its scale with the rows in sight.
      style: { width: "100%", height: 306 },
    })]
    : [];
  return [
    ...outside,
    // The buttons come first: whatever a reading needs, they stay in sight.
    ChoiceGrid(`${id}/act/grid`, ACTIONS.map((action) => {
      const key = `${id}/act/${action}`;
      return Choice(key, {
        label: S.tfs(`ui.helm.${action}`),
        selected: chosen[action],
        event: bind(key, documentAction(doc, action, {})),
        disabled: !active || !state.steering || (state.setting_down === true && action !== "release"),
      });
    }), {}),
    LabeledList(`${id}/readings`, [
      { label: S.tfs("ui.helm.status"), value: status },
      { label: S.tfs("ui.helm.speed"), value: `${(state.speed ?? 0).toFixed(1)} m/s` },
      { label: S.tfs("ui.helm.height"), value: S.tfs("ui.helm.levels", { levels: (state.level ?? 0).toFixed(1) }) },
      {
        label: S.tfs("ui.helm.site"),
        value: S.tfs(site ? `ui.helm.site_${site}` : state.speed || state.climbing ? "ui.helm.site_unknown" : "ui.helm.site_looking"),
        ...(site ? { tone: site === "free" ? "on" as const : "off" as const } : {}),
      },
      ...(side ? [{ label: S.tfs("ui.helm.side"), value: S.tfs(`ui.helm.side_${side}`) }] : []),
    ]),
  ];
}
