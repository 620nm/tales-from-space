// The helm of a ship (content/lib/shuttles/helm.luau). The direction comes from
// the movement keys; the panel has what they cannot say: up, down and stop.
import type { UiNode } from "@lunatic/ui";
import { Choice, ChoiceGrid, LabeledList, Viewport } from "@lunatic/ui";
import type { DocumentIdentity, HelmState } from "../document-model";
import { documentAction } from "../document-action";
import { bind } from "../view";
import * as S from "../strings";

const ACTIONS = ["climb", "level", "descend", "stop", "land", "release"] as const;
const REASONS = ["ship", "wall", "roof", "edge", "power", "built", "cables", "ground", "other"];

const SITES = ["free", "edge", "roof", "rough", "void", "ship", "pad", "built", "cables", "other"];
const SIDES = ["bow", "stern", "port", "starboard", "middle"];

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
        value: S.tfs(site ? `ui.helm.site_${site}` : "ui.helm.site_unknown"),
        ...(site ? { tone: site === "free" ? "on" as const : "off" as const } : {}),
      },
      ...(side ? [{ label: S.tfs("ui.helm.side"), value: S.tfs(`ui.helm.side_${side}`) }] : []),
    ]),
  ];
}
