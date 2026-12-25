// Vessel and flow-meter panels (`content/lib/vessel_panel.luau`,
// `content/lib/breathing.luau`): portable gas canisters, liquid dewars,
// stationary tanks, held breathing tanks, and pipe flow meters.
import type { Json, ListRow, SliderScale, Tone, UiNode } from "@lunatic/ui";
import { Gauge, LabeledList, Section, Stack } from "@lunatic/ui";
import type {
  DocumentIdentity,
  LiveMatter,
  LiveProperty,
  VesselPanelState,
} from "../document-model";
import { OPPOSITE } from "../document-model";
import { documentAction, scriptAction } from "../document-action";
import { matterBlock } from "../matter-block";
import { press, row, text } from "../view";
import * as S from "../strings";
import { actionNodes } from "./extras";
import { formatDialValue, rangeDial } from "./range-dial";

type Live = Record<string, LiveProperty>;
type NumberRow = Extract<LiveProperty, { kind: "number" }>;

const reading = (live: Live, key: string): Json | undefined => {
  const prop = live[key];
  return prop?.kind === "reading" ? prop.value : undefined;
};

const switched = (live: Live, key: string): boolean | undefined => {
  const prop = live[key];
  return prop?.kind === "bool" ? prop.value : undefined;
};

const matterOf = (live: Live, key: string): LiveMatter | null => {
  const prop = live[key];
  return prop?.kind === "matter" ? prop.value : null;
};

const BAND_TONE: Record<string, Tone> = {
  full: "on",
  holding: "on",
  low: "idle",
  nearly_empty: "off",
  empty: "off",
};

function dialRow(
  id: string,
  doc: DocumentIdentity,
  field: string,
  label: string,
  unit: string,
  dial: NumberRow,
  active: boolean,
  scale: SliderScale = "logit",
): UiNode {
  return rangeDial(`${id}/set/${field}`, {
    label,
    value: dial.value,
    min: dial.min,
    max: dial.max,
    step: dial.step,
    decimals: dial.decimals,
    unit,
    scale,
    disabled: !active,
    onCommit: (to) => scriptAction(doc, field, formatDialValue(to)),
  });
}

function pressureGauge(id: string, live: Live): UiNode[] {
  const holding = reading(live, "holding_kpa");
  const rated = reading(live, "rated_kpa");
  if (typeof holding !== "number" || typeof rated !== "number" || rated <= 0) return [];
  const share = Math.max(0, Math.min(1, holding / rated));
  return [Gauge(`${id}/gauge`, share, { tone: share >= 0.9 ? "off" : share >= 0.7 ? "idle" : "on" })];
}

function matterSection(id: string, key: string, heading: string, body: LiveMatter | null): UiNode[] {
  if (!body) return [];
  return [Section(`${id}/matter/${key}`, heading, [
    matterBlock(`${id}/matter/${key}/body`, { ...body, section: null }),
  ])];
}

function canisterBody(
  id: string,
  doc: DocumentIdentity,
  liquid: boolean,
  live: Live,
  active: boolean,
): UiNode[] {
  const rows: ListRow[] = [];
  const connected = reading(live, "port_connected") === true;
  rows.push({
    label: S.tfs("module.canister.port"),
    value: S.tfs(connected ? "module.canister.port.connected" : "module.canister.port.loose"),
    tone: connected ? "on" : "idle",
  });
  const relief = reading(live, "relief_kpa");
  if (liquid && typeof relief === "number") {
    rows.push({ label: S.tfs("module.canister.relief"), value: `${relief.toFixed(0)} kPa` });
  }
  const rated = reading(live, "rated_kpa");
  const band = reading(live, "band");
  if (typeof rated === "number") {
    const ratedText = `${rated.toFixed(0)} kPa`;
    if (typeof band === "string" && BAND_TONE[band]) {
      rows.push({
        label: S.tfs("module.holder.rating"),
        value: S.tfs(`module.holder.band.${band}`, { rated: ratedText }),
        tone: BAND_TONE[band],
      });
    } else {
      rows.push({ label: S.tfs("module.holder.rating"), value: ratedText });
    }
  }
  if (reading(live, "unlimited") === true) {
    rows.push({
      label: S.tfs("module.holder.supply"),
      value: S.tfs("module.holder.supply.unlimited"),
      tone: "on",
    });
  }

  const ruptured = reading(live, "ruptured") === true;
  const open = switched(live, "valve_open") === true;
  const valveRow = ruptured
    ? row(`${id}/toggle/open`, [
        text(`${id}/toggle/open/label`, S.tfs("module.canister.valve"), ["grow", "list-label"]),
        text(`${id}/toggle/open/switch`, S.tfs("module.canister.unavailable.broken"), ["hint"]),
      ], { cls: ["list-row"] })
    : row(`${id}/toggle/open`, [
        text(`${id}/toggle/open/label`, S.tfs("module.canister.valve"), ["grow", "list-label"]),
        press(
          `${id}/toggle/open/switch`,
          S.tfs(open ? "module.canister.valve.open" : "module.canister.valve.shut"),
          documentAction(doc, "open", {}),
          { variant: open ? "selected" : "primary", disabled: !active },
        ),
      ], { cls: ["list-row"] });

  const dialKey = liquid ? "rate_lps" : "release_kpa";
  const dialProp = live[dialKey];
  const dialNode = dialProp?.kind === "number"
    ? [dialRow(
        id,
        doc,
        dialKey,
        S.tfs(liquid ? "module.canister.rate" : "module.canister.release"),
        liquid ? "L/s" : "kPa",
        dialProp,
        active && !ruptured,
      )]
    : [];

  return [
    LabeledList(`${id}/readouts`, rows),
    ...pressureGauge(id, live),
    valveRow,
    ...dialNode,
    ...matterSection(id, "holder", S.tfs("module.holder.contents"), matterOf(live, "matter.holder")),
  ];
}

/** One pipe mouth's line reading, or that no pipe is joined there. */
export function formatPort(kpa: Json | undefined, tempK: Json | undefined): { value: string; tone?: Tone } {
  if (typeof kpa !== "number") {
    return { value: S.tfs("ui.pipe.line_none"), tone: "off" };
  }
  if (kpa >= 0.05 && typeof tempK === "number") {
    return { value: `${kpa.toFixed(1)} kPa · ${tempK.toFixed(0)} K` };
  }
  return { value: `${kpa.toFixed(1)} kPa` };
}

function tankBody(
  id: string,
  doc: DocumentIdentity,
  state: Extract<VesselPanelState, { kind: "tank" }>,
  live: Live,
  active: boolean,
): UiNode[] {
  const rows: ListRow[] = [];
  const rated = reading(live, "rated_kpa");
  if (typeof rated === "number") {
    rows.push({ label: S.tfs("module.holder.rating"), value: `${rated.toFixed(0)} kPa` });
  }
  if (reading(live, "unlimited") === true) {
    rows.push({
      label: S.tfs("module.holder.supply"),
      value: S.tfs("module.holder.supply.unlimited"),
      tone: "on",
    });
  }
  const inverted = switched(live, "inverted");
  if (inverted !== undefined) {
    const back = state.back ?? "west";
    rows.push({
      label: S.tfs("module.tank.flow"),
      value: S.tfs(`module.tank.flow.${inverted ? `${OPPOSITE[back]}_to_${back}` : `${back}_to_${OPPOSITE[back]}`}`),
      tone: "on",
    });
  }
  const hasPorts = "in_kpa" in live || "out_kpa" in live;
  if (hasPorts) {
    const inletKpa = reading(live, inverted === true ? "out_kpa" : "in_kpa");
    const inletK = reading(live, inverted === true ? "out_k" : "in_k");
    const outletKpa = reading(live, inverted === true ? "in_kpa" : "out_kpa");
    const outletK = reading(live, inverted === true ? "in_k" : "out_k");
    const holding = reading(live, "holding_kpa");
    const holder = matterOf(live, "matter.holder");
    const inlet = formatPort(inletKpa, inletK);
    const outlet = formatPort(outletKpa, outletK);
    rows.push({ label: S.tfs("module.tank.inlet"), value: inlet.value, tone: inlet.tone });
    if (typeof holding === "number") {
      const chamber = formatPort(holding, holder?.temperature_k);
      rows.push({ label: S.tfs("module.tank.chamber"), value: chamber.value, tone: chamber.tone });
    }
    rows.push({ label: S.tfs("module.tank.outlet"), value: outlet.value, tone: outlet.tone });
  }
  const dials: UiNode[] = [];
  const stopDial = live["stop_kpa"];
  if (stopDial?.kind === "number") {
    dials.push(dialRow(id, doc, "stop_kpa", S.tfs("module.tank.intake_limit"), "kPa", stopDial, active));
  }
  const targetDial = live["target_kpa"];
  if (targetDial?.kind === "number") {
    dials.push(dialRow(id, doc, "target_kpa", S.tfs("module.tank.release_pressure"), "kPa", targetDial, active));
  }
  const actions = state.actions ?? [];
  return [
    ...(rows.length ? [LabeledList(`${id}/readouts`, rows)] : []),
    ...pressureGauge(id, live),
    ...dials,
    ...matterSection(id, "holder", S.tfs("module.holder.contents"), matterOf(live, "matter.holder")),
    ...(actions.length ? [Stack(`${id}/act`, actionNodes(id, doc, actions, active), { dir: "column", gap: 4 })] : []),
  ];
}

function heldTankBody(
  id: string,
  doc: DocumentIdentity,
  internals: boolean,
  live: Live,
  active: boolean,
): UiNode[] {
  const rows: ListRow[] = [{
    label: S.tfs("module.tank.internals"),
    value: S.tfs(internals ? "module.tank.internals.connected" : "module.tank.internals.shut"),
    tone: internals ? "on" : "idle",
  }];
  const release = live["tank.release_kpa"];
  return [
    LabeledList(`${id}/readouts`, rows),
    ...(release?.kind === "number"
      ? [dialRow(id, doc, "release_kpa", S.tfs("module.tank.release_pressure"), "kPa", release, active)]
      : []),
    ...matterSection(id, "holder", S.tfs("module.holder.contents"), matterOf(live, "matter.holder")),
  ];
}

function meterBody(id: string, live: Live): UiNode[] {
  if (reading(live, "meter.connected") !== true) {
    return [LabeledList(`${id}/readouts`, [{
      label: S.tfs("module.meter.pipe"),
      value: S.tfs("module.meter.pipe.none"),
      tone: "off",
    }])];
  }
  const dial = reading(live, "meter.dial_percent");
  const gauge = typeof dial === "number"
    ? [Gauge(`${id}/gauge`, Math.max(0, Math.min(1, dial / 100)), { tone: "on" })]
    : [];
  return [
    ...gauge,
    ...matterSection(id, "meter", S.tfs("module.meter.line"), matterOf(live, "matter.meter")),
  ];
}

export function vesselBody(
  id: string,
  doc: DocumentIdentity,
  state: VesselPanelState,
  live: Live | undefined,
  active: boolean,
): UiNode[] {
  if (!live) return [text(`${id}/unavailable`, S.tfs("ui.document.unavailable"), ["notice"])];
  if (state.kind === "canister") return canisterBody(id, doc, state.liquid === true, live, active);
  if (state.kind === "tank") return tankBody(id, doc, state, live, active);
  if (state.kind === "held_tank") return heldTankBody(id, doc, state.internals === true, live, active);
  return meterBody(id, live);
}

/** Where a process machine's gas goes with no pipe on its outlet
 * (`content/lib/process/open_outlet.luau`). */
export function openOutlet(docked: LiveMatter | null): { value: string; tone: Tone } {
  return {
    value: S.tfs(docked?.sealed ? "module.open_outlet.vessel" : "module.open_outlet.room"),
    tone: "idle",
  };
}
