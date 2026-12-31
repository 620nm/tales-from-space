// Wall-mounted shower configuration panel (`content/lib/radiation/shower_control.luau`):
// flow rate (0..50 L/min), inline electric heater toggle, temperature setpoint
// (1..99 C), and live electrical heater draw (`live.draw_w`).
import type { ListRow, UiNode } from "@lunatic/ui";
import { LabeledList, Section } from "@lunatic/ui";
import type {
  DocumentIdentity,
  LiveProperty,
  ShowerPanelState,
} from "../document-model";
import { documentAction, scriptAction } from "../document-action";
import { press, row, text } from "../view";
import * as S from "../strings";
import { formatDialValue, rangeDial } from "./range-dial";

type Live = Record<string, LiveProperty>;

function readDrawW(live: Live | undefined): number {
  const prop = live?.draw_w;
  if (prop?.kind === "number" && Number.isFinite(prop.value)) return prop.value;
  if (prop?.kind === "reading" && typeof prop.value === "number" && Number.isFinite(prop.value)) {
    return prop.value;
  }
  return 0;
}

function formatDraw(watts: number): string {
  if (watts >= 1000) return S.tfs("ui.shower.kilowatts", { value: (watts / 1000).toFixed(1) });
  return S.tfs("ui.shower.watts", { value: Math.round(watts).toString() });
}

function statusRows(state: ShowerPanelState, drawW: number): ListRow[] {
  const supply = state.wet
    ? (typeof state.supply_c === "number" && Number.isFinite(state.supply_c)
      ? S.tfs("ui.shower.supply_wet_temp", { value: state.supply_c.toFixed(1) })
      : S.tfs("ui.shower.supply_wet"))
    : S.tfs("ui.shower.supply_dry");
  return [
    {
      label: S.tfs("ui.shower.valve"),
      value: S.tfs(state.on ? "ui.shower.on" : "ui.shower.off"),
      tone: state.on ? "on" : "off",
    },
    {
      label: S.tfs("ui.shower.supply"),
      value: supply,
      tone: state.wet ? "on" : "idle",
    },
    {
      label: S.tfs("ui.shower.power"),
      value: S.tfs(state.powered ? "ui.shower.powered" : "ui.shower.unpowered"),
      tone: state.powered ? "on" : "off",
    },
    {
      label: S.tfs("ui.shower.draw"),
      value: formatDraw(drawW),
      tone: drawW > 0 ? "on" : "idle",
    },
  ];
}

export function showerBody(
  id: string,
  doc: DocumentIdentity,
  state: ShowerPanelState,
  live: Live | undefined,
  active: boolean,
): UiNode[] {
  const drawW = readDrawW(live);
  const unitLpm = S.tfs("ui.shower.unit_lpm");
  const unitC = S.tfs("ui.shower.unit_c");
  const out: UiNode[] = [
    Section(`${id}/status`, S.tfs("ui.shower.heading"), [
      LabeledList(`${id}/readouts`, statusRows(state, drawW)),
    ]),
    rangeDial(`${id}/set/flow_lpm`, {
      label: S.tfs("ui.shower.flow_rate"),
      value: state.flow_lpm,
      min: state.flow_min,
      max: state.flow_max,
      step: 1,
      decimals: 0,
      unit: unitLpm,
      bookmarks: [],
      disabled: !active,
      onCommit: (to) => scriptAction(doc, "flow_lpm", formatDialValue(to)),
    }),
    row(`${id}/toggle/heater_on`, [
      text(`${id}/toggle/heater_on/label`, S.tfs("ui.shower.heater"), ["grow", "list-label"]),
      press(
        `${id}/toggle/heater_on/switch`,
        S.tfs(state.heater_on ? "ui.shower.on" : "ui.shower.off"),
        documentAction(doc, "heater_on", {}),
        { variant: state.heater_on ? "selected" : "primary", disabled: !active },
      ),
    ], { cls: ["list-row"] }),
  ];
  if (state.heater_on && !state.powered) {
    out.push(text(`${id}/unpowered`, S.tfs("ui.shower.heater_unpowered"), ["notice"]));
  }
  out.push(rangeDial(`${id}/set/temp_c`, {
    label: S.tfs("ui.shower.temperature"),
    value: state.temp_c,
    min: state.temp_min,
    max: state.temp_max,
    step: 1,
    decimals: 0,
    unit: unitC,
    bookmarks: [],
    disabled: !active,
    onCommit: (to) => scriptAction(doc, "temp_c", formatDialValue(to)),
  }));
  return out;
}
