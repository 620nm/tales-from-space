// The pyrolyzer's panel (`content/lib/process/pyrolyzer.luau`): what comes in,
// how hot the furnace is, what waits in the drawer, and where the gas goes.
import type { Json, ListRow, Tone, UiNode } from "@lunatic/ui";
import { LabeledList, Notice, Section, Stack } from "@lunatic/ui";
import type { DocumentIdentity, LiveMatter, LiveProperty, PyrolyzerState } from "../document-model";
import { OPPOSITE } from "../document-model";
import { documentAction, scriptAction } from "../document-action";
import { kelvin, kpa, matterBlock, moles } from "../matter-block";
import { press, row, text } from "../view";
import * as S from "../strings";
import { actionNodes } from "./extras";
import { formatDialValue, rangeDial } from "./range-dial";
import { formatPort, openOutlet } from "./vessel";

type Live = Record<string, LiveProperty>;

const STATUS_TONE: Record<PyrolyzerState["status"], Tone> = {
  cracking: "on",
  heating: "on",
  standby: "idle",
  waiting: "idle",
  bay_open: "idle",
  panel_open: "idle",
  off: "off",
  outlet_blocked: "off",
  drawer_full: "off",
  destroyed: "off",
};

const reading = (live: Live, key: string): Json | undefined => {
  const prop = live[key];
  return prop?.kind === "reading" ? prop.value : undefined;
};

const switched = (live: Live, key: string): boolean => {
  const prop = live[key];
  return prop?.kind === "bool" && prop.value;
};

const matterOf = (live: Live, key: string): LiveMatter | null => {
  const prop = live[key];
  return prop?.kind === "matter" ? prop.value : null;
};

/** Moles of one substance in one phase of a body of matter. */
function held(body: LiveMatter | null, phase: string, key: string): number {
  const state = body?.states?.find((entry) => entry.phase === phase);
  return state?.rows?.find((entry) => entry.key === key)?.moles ?? 0;
}

function switchRow(
  id: string,
  doc: DocumentIdentity,
  action: string,
  label: string,
  value: string,
  selected: boolean,
  active: boolean,
): UiNode {
  return row(`${id}/toggle/${action}`, [
    text(`${id}/toggle/${action}/label`, label, ["grow", "list-label"]),
    press(`${id}/toggle/${action}/switch`, value, documentAction(doc, action, {}), {
      variant: selected ? "selected" : "primary",
      disabled: !active,
    }),
  ], { cls: ["list-row"] });
}

export function pyrolyzerBody(
  id: string,
  doc: DocumentIdentity,
  state: PyrolyzerState,
  live: Live | undefined,
  active: boolean,
): UiNode[] {
  if (!live) return [text(`${id}/unavailable`, S.tfs("ui.document.unavailable"), ["notice"])];
  const forward = !switched(live, "inverted");
  const back = formatPort(reading(live, "in_kpa"), reading(live, "in_k"));
  const front = formatPort(reading(live, "out_kpa"), reading(live, "out_k"));
  const inlet = forward ? back : front;
  const outlet = forward ? front : back;
  const chamber = matterOf(live, "matter.holder");
  const charged = (chamber?.states?.length ?? 0) > 0;
  const pressure = reading(live, "holding_kpa");
  const vessel = reading(live, "dock.vessel");
  const docked = matterOf(live, "matter.dock");
  const carbon = held(chamber, "solid", "carbon");
  const limit = state.carbon_limit_mol;
  const rows: ListRow[] = [
    {
      label: S.tfs("module.pyrolyzer.status"),
      value: S.tfs(`module.pyrolyzer.status.${state.status}`),
      tone: STATUS_TONE[state.status],
    },
    {
      label: S.tfs(`module.pyrolyzer.inlet.${forward ? state.back : OPPOSITE[state.back]}`),
      ...inlet,
    },
    {
      label: S.tfs("module.dock.vessel"),
      value: typeof vessel === "string" ? vessel : S.tfs("module.dock.vessel.empty"),
      tone: typeof vessel === "string" ? "on" : "idle",
    },
    {
      label: S.tfs("module.pyrolyzer.pressure"),
      value: typeof pressure === "number" ? kpa(pressure) : S.tfs("ui.document.unavailable"),
      tone: state.status === "outlet_blocked" ? "off" : "idle",
    },
    ...(charged && chamber
      ? [{ label: S.tfs("module.dock.temperature"), value: kelvin(chamber.temperature_k) }]
      : []),
    {
      label: S.tfs("module.pyrolyzer.drawer"),
      value: moles(held(chamber, "solid", "polymer_resin")),
    },
    {
      label: S.tfs("module.pyrolyzer.fouling"),
      value: S.tfs("module.pyrolyzer.load", { held: moles(carbon), limit: moles(limit) }),
      tone: carbon >= limit ? "off" : "idle",
    },
    {
      label: S.tfs("module.pyrolyzer.hot_spot"),
      value: S.tfs("module.pyrolyzer.excess", { delta: state.hot_spot_k.toFixed(1) }),
      tone: state.hot_spot_k > 0 ? "off" : "idle",
    },
    {
      label: S.tfs(`module.pyrolyzer.outlet.${forward ? OPPOSITE[state.back] : state.back}`),
      ...(typeof reading(live, forward ? "out_kpa" : "in_kpa") === "number" ? outlet : openOutlet(docked)),
    },
  ];
  const on = switched(live, "on");
  const dial = state.target_k;
  return [
    LabeledList(`${id}/readouts`, rows),
    ...(state.feed === "tholin_slurry" || held(chamber, "gas", "hcn") > 0
      ? [Notice(`${id}/offgas`, S.tfs("module.pyrolyzer.offgas"), { tone: "off" })]
      : []),
    switchRow(
      id,
      doc,
      "on",
      S.tfs("module.pyrolyzer.element"),
      S.tfs(on ? "module.pyrolyzer.element.on" : "module.pyrolyzer.element.off"),
      on,
      active,
    ),
    switchRow(
      id,
      doc,
      "bay",
      S.tfs("module.pyrolyzer.bay"),
      S.tfs(state.bay_open ? "module.pyrolyzer.bay.open" : "module.pyrolyzer.bay.shut"),
      state.bay_open,
      active,
    ),
    rangeDial(`${id}/set/temperature`, {
      label: S.tfs("module.pyrolyzer.setpoint"),
      value: dial.value,
      min: dial.min,
      max: dial.max,
      step: dial.step,
      decimals: dial.decimals,
      unit: "K",
      disabled: !active,
      onCommit: (to) => scriptAction(doc, "temperature", formatDialValue(to)),
    }),
    Notice(`${id}/feed-guide`, S.tfs(`module.pyrolyzer.feed.${state.feed ?? "unknown"}`, {
      min: dial.min,
      max: dial.max,
    }), { tone: "idle" }),
    ...(carbon > 0
      ? [Notice(`${id}/service`, S.tfs("module.pyrolyzer.service"), { tone: "off" })]
      : []),
    Stack(`${id}/act`, actionNodes(id, doc, state.actions ?? [], active), { dir: "column", gap: 4 }),
    ...(charged && chamber
      ? [Section(`${id}/matter/holder`, S.tfs("module.pyrolyzer.charge"), [
          matterBlock(`${id}/matter/holder/body`, { ...chamber, section: null }),
        ])]
      : []),
    ...(docked
      ? [Section(`${id}/matter/dock`, S.tfs("module.dock.contents"), [
          matterBlock(`${id}/matter/dock/body`, { ...docked, section: null }),
        ])]
      : []),
  ];
}
