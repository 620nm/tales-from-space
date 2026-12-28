// The power readout of worn gear: each piece's charge, what it draws and how
// long that leaves (content/lib/cell_gear.luau sends one document a piece).
import type { UiLabel, UiNode } from "@lunatic/ui";
import type { GameplayView } from "../model";
import type { PanelDocument, ScriptState } from "../document-model";
import { MAIN_HUD_SCOPE, id as scopeId, type HudScope } from "../hud-scope";
import { renderLabel } from "../labels";
import { column, row, some, text } from "../view";
import { tfs } from "../strings";

interface GearInternals {
  connected: boolean;
  pressure_kpa?: number;
}
interface Gear {
  label: UiLabel;
  order: number;
  status: "on" | "off" | "empty" | "flat";
  charge: number;
  watts?: number;
  seconds_left?: number;
  core_c?: number;
  internals?: GearInternals;
}
interface GearSurface { presentation: "gear"; gear?: Gear }

export function gearSurface(doc: PanelDocument): GearSurface | undefined {
  if (doc.state?.document !== "script") return undefined;
  const data = (doc.state as Partial<ScriptState>).data as { presentation?: unknown } | undefined;
  return data?.presentation === "gear" ? data as unknown as GearSurface : undefined;
}

/** `10m`, `9m59s`, `59s`; hours drop the seconds. */
export function timeLeft(total: number): string {
  const seconds = Math.max(0, Math.floor(total));
  const h = Math.floor(seconds / 3600), m = Math.floor(seconds / 60) % 60, s = seconds % 60;
  if (h) return m ? tfs("ui.gear.time_hm", { h, m }) : tfs("ui.gear.time_h", { h });
  if (m) return s ? tfs("ui.gear.time_ms", { m, s }) : tfs("ui.gear.time_m", { m });
  return tfs("ui.gear.time_s", { s });
}

function reading(gear: Gear): string {
  if (gear.status === "empty") return tfs("ui.gear.no_cell");
  if (gear.status === "flat") return tfs("ui.gear.flat");
  return gear.seconds_left === undefined ? tfs("ui.gear.idle") : timeLeft(gear.seconds_left);
}

const NAME = { width: 72, minWidth: 72 } as const;
const FIGURE = { width: 48, minWidth: 48, textAlign: "right" } as const;
const LEFT = { width: 64, minWidth: 64, textAlign: "right" } as const;
const ROW = { alignItems: "center", gap: 8, whiteSpace: "nowrap" } as const;
const CELL = { width: 72, minWidth: 72, height: 8, marginTop: 0, marginBottom: 0 } as const;

function gearRow(id: string, gear: Gear): UiNode {
  const share = Math.max(0, Math.min(1, gear.charge));
  const low = gear.status === "flat" || gear.status === "empty" || share < 0.15;
  return row(id, [
    text(`${id}/name`, renderLabel(gear.label), ["status-key"], NAME),
    {
      id: `${id}/cell`, type: "progress" as const, class: low ? ["gauge", "gear-low"] : ["gauge"],
      value: String(share), style: CELL,
    },
    text(`${id}/percent`, tfs("ui.gear.percent", { percent: Math.round(share * 100) }), [], FIGURE),
    text(`${id}/watts`, tfs("ui.gear.watts", { watts: Math.round(gear.watts ?? 0) }), [], FIGURE),
    text(`${id}/left`, reading(gear), low ? ["gear-low"] : [], LEFT),
  ], { style: ROW });
}

/** Worn pieces in their declared order; nothing worn draws nothing. */
export function gearPower(view: GameplayView, scope: HudScope = MAIN_HUD_SCOPE): UiNode | null {
  const pieces = Object.values(view.documents ?? {})
    .flatMap((doc) => { const gear = gearSurface(doc)?.gear; return gear ? [{ doc, gear }] : []; })
    .sort((left, right) => left.gear.order - right.gear.order);
  if (!pieces.length) return null;
  const core = pieces.find(({ gear }) => gear.core_c !== undefined)?.gear.core_c;
  const internals = pieces.find(({ gear }) => gear.internals !== undefined)?.gear.internals;
  return column(scopeId(scope, "gear-power"), some(
    ...pieces.map(({ doc, gear }) => gearRow(scopeId(scope, `gear/${doc.id}`), gear)),
    core === undefined ? null : row(scopeId(scope, "gear-core"), [
      text(scopeId(scope, "gear-core/name"), tfs("ui.gear.body"), ["status-key"], NAME),
      text(scopeId(scope, "gear-core/value"), tfs("ui.gear.celsius", { degrees: core.toFixed(1) })),
    ], { style: ROW }),
    internals === undefined ? null : row(scopeId(scope, "gear-internals"), [
      text(scopeId(scope, "gear-internals/name"), tfs("ui.gear.internals"), ["status-key"], NAME),
      text(
        scopeId(scope, "gear-internals/value"),
        internals.connected
          ? tfs("ui.gear.internals_kpa", { kpa: Math.round(internals.pressure_kpa ?? 0) })
          : tfs("ui.gear.internals_none"),
        internals.connected && (internals.pressure_kpa ?? 0) <= 20 ? ["gear-low"] : [],
      ),
    ], { style: ROW }),
  ), { cls: ["gear-power"] });
}
