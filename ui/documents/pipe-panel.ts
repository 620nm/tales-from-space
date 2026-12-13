// Pipe-network machine panels (content/lib/pipe_panel.luau) and remote
// endpoint cards inside an air alarm's Controls workspace (`live.linked`).
// Every control reads live declared properties and emits either a local
// script action or a remote `<address>/<field>[/<value>]` action.
import type { Json, ListRow, Tone, UiEventResult, UiNode } from "@lunatic/ui";
import { Gauge, LabeledList, Section, Stack } from "@lunatic/ui";
import type {
  DocumentIdentity,
  LinkedLiveEntry,
  LiveProperty,
  PartSlotReading,
  PipePanelState,
} from "../document-model";
import { documentAction, scriptAction } from "../document-action";
import { entry, press, row, text } from "../view";
import * as S from "../strings";

type Live = Record<string, LiveProperty>;
type NumberRow = Extract<LiveProperty, { kind: "number" }>;

interface PipeSender {
  toggle: (field: string) => UiEventResult;
  choice: (field: string, value: string) => UiEventResult;
  set: (field: string, value: string) => UiEventResult;
}

const REACH: Record<string, string> = {
  "1": "ui.scrubber.reach_tile",
  "5": "ui.scrubber.reach_cardinals",
  "9": "ui.scrubber.reach_ring",
};

const reading = (live: Live, key: string): Json | undefined => {
  const prop = live[key];
  return prop?.kind === "reading" ? prop.value : undefined;
};

const switched = (live: Live, key: string): boolean | undefined => {
  const prop = live[key];
  return prop?.kind === "bool" ? prop.value : undefined;
};

const numRow = (live: Live, key: string): NumberRow | undefined => {
  const prop = live[key];
  return prop?.kind === "number" ? prop : undefined;
};

const fmtKpa = (value: number, places = 1): string => S.tfs("ui.pipe.kpa", { value: value.toFixed(places) });
const fmtK = (value: number): string => S.tfs("ui.pipe.kelvin", { value: value.toFixed(1) });

function pressureText(value: Json | undefined, limit?: Json): string {
  if (typeof value !== "number") return S.tfs("ui.pipe.line_none");
  const base = fmtKpa(value, limit !== undefined ? 0 : 1);
  if (typeof limit === "number" && value >= limit) {
    return S.tfs("ui.pipe.line_full", { pressure: base });
  }
  return base;
}

function lineGauge(id: string, live: Live): UiNode[] {
  const line = reading(live, "line_kpa");
  const limit = reading(live, "line_limit_kpa");
  if (typeof line !== "number" || typeof limit !== "number" || limit <= 0) return [];
  const share = Math.max(0, Math.min(1, line / limit));
  return [Gauge(`${id}/line/gauge`, share, { tone: share >= 1 ? "off" : share >= 0.8 ? "idle" : "on" })];
}

function thermoGauge(id: string, live: Live): UiNode[] {
  const target = numRow(live, "target_k");
  if (!target || typeof target.max !== "number" || target.max <= target.min) return [];
  const share = Math.max(0, Math.min(1, (target.value - target.min) / (target.max - target.min)));
  return [Gauge(`${id}/thermo/gauge`, share, { tone: "idle" })];
}

function dialNode(
  id: string,
  sender: PipeSender,
  key: string,
  label: string,
  unit: string,
  dial: NumberRow,
  active: boolean,
  scale = 1,
): UiNode {
  const max = typeof dial.max === "number" ? dial.max : undefined;
  const step = dial.step && dial.step > 0 ? dial.step : 1;
  const places = scale > 1 ? 0 : (dial.decimals ?? 0);
  const clamp = (to: number): number => Math.max(dial.min, max !== undefined ? Math.min(max, to) : to);
  const show = (stored: number): string => (stored * scale).toFixed(places);
  const rangeLabel = max !== undefined
    ? S.range(show(dial.min), show(max), unit)
    : S.rangeFrom(show(dial.min), unit);
  const send = (stored: number) => sender.set(key, String(stored));
  return Stack(`${id}/set/${key}`, [
    row(`${id}/set/${key}/head`, [
      text(`${id}/set/${key}/label`, label, ["grow", "list-label"]),
      text(`${id}/set/${key}/range`, rangeLabel, ["hint"]),
    ], { cls: ["list-row"] }),
    Stack(`${id}/set/${key}/controls`, [
      press(`${id}/set/${key}/down`, S.LOWER, send(clamp(dial.value - step)), {
        disabled: !active || dial.value <= dial.min,
      }),
      entry(`${id}/set/${key}/value`, show(dial.value), (typed) => {
        const wanted = Number(typed);
        return Number.isFinite(wanted) ? send(wanted / scale) : undefined;
      }, { cls: ["num"], disabled: !active, label }),
      press(`${id}/set/${key}/up`, S.RAISE, send(clamp(dial.value + step)), {
        disabled: !active || (max !== undefined && dial.value >= max),
      }),
    ], { align: "center", gap: 4 }),
  ], { dir: "column", gap: 4, cls: ["card"] });
}

function switchWords(machine: string, live: Live): {
  heading: string;
  onState: string;
  offState: string;
  onAction: string;
  offAction: string;
} {
  if (machine === "digital_valve" || (live.in_kpa !== undefined && live.out_kpa !== undefined && !live.target_kpa && !live.rate_lps && !live.ratio && !live.target_k)) {
    return {
      heading: "ui.pipe.valve",
      onState: "ui.pipe.open",
      offState: "ui.pipe.shut",
      onAction: "ui.pipe.shut_action",
      offAction: "ui.pipe.open_action",
    };
  }
  if (machine === "passive_gate") {
    return {
      heading: "ui.pipe.gate",
      onState: "ui.pipe.open",
      offState: "ui.pipe.shut",
      onAction: "ui.pipe.shut_action",
      offAction: "ui.pipe.open_action",
    };
  }
  if (machine === "pressure_valve" || machine === "temperature_gate" || live.inverted !== undefined) {
    return {
      heading: "ui.pipe.gate",
      onState: "ui.pipe.armed",
      offState: "ui.pipe.shut",
      onAction: "ui.pipe.disarm_action",
      offAction: "ui.pipe.arm_action",
    };
  }
  return {
    heading: "ui.pipe.power",
    onState: "ui.pipe.on",
    offState: "ui.pipe.off",
    onAction: "ui.pipe.turn_off",
    offAction: "ui.pipe.turn_on",
  };
}

function gasRoster(id: string, sender: PipeSender, live: Live, active: boolean, withWholeAir: boolean): UiNode[] {
  const filter = live.filter;
  const nodes: UiNode[] = [];
  if (withWholeAir) {
    const all = switched(live, "whole_air");
    if (all !== undefined) {
      nodes.push(row(`${id}/toggle/whole_air`, [
        text(`${id}/toggle/whole_air/label`, S.tfs("ui.scrubber.roster"), ["grow", "list-label"]),
        press(`${id}/toggle/whole_air/switch`, S.tfs(all ? "ui.scrubber.roster_all" : "ui.scrubber.roster_selected"), sender.toggle("whole_air"), {
          variant: all ? "selected" : "ghost",
          disabled: !active,
        }),
      ], { cls: ["list-row"] }));
    }
  }
  if (filter?.kind === "key_set") {
    let run: UiNode[] = [];
    let heading: string | null | undefined = undefined;
    const flush = () => {
      if (run.length) nodes.push(Stack(`${id}/filter/run/${nodes.length}`, run, { gap: 4, wrap: true }));
      run = [];
    };
    filter.options.forEach((key, index) => {
      const group = filter.groups[index] ?? null;
      if (group !== heading) {
        flush();
        heading = group;
        if (group) nodes.push(text(`${id}/filter/heading/${index}`, group, ["list-label"]));
      }
      run.push(press(`${id}/toggle/filter/${key}`, filter.names[index] ?? key, sender.choice("filter", key), {
        variant: filter.value.includes(key) ? "selected" : "ghost",
        disabled: !active,
      }));
    });
    flush();
  }
  return nodes;
}

function serviceRow(id: string, sender: PipeSender, live: Live, active: boolean): UiNode[] {
  const service = live.service;
  if (service?.kind !== "choice") return [];
  return [row(`${id}/service`, service.options.map((factor) => press(
    `${id}/toggle/service/${factor}`,
    S.tfs(REACH[factor] ?? "ui.scrubber.reach_factor", { factor: `${factor}×` }),
    sender.choice("service", factor),
    { variant: service.value === factor ? "selected" : "ghost", disabled: !active || service.value === factor },
  )), { gap: 4 })];
}

function partSlots(live: Live): PartSlotReading[] {
  const prop = live.parts;
  if (prop?.kind !== "reading" || !Array.isArray(prop.value)) return [];
  return prop.value.filter((item): item is PartSlotReading =>
    !!item
    && typeof item === "object"
    && !Array.isArray(item)
    && typeof (item as { name?: unknown }).name === "string"
    && typeof (item as { tier?: unknown }).tier === "number"
    && typeof (item as { efficiency?: unknown }).efficiency === "number"
  );
}

function partsSection(id: string, live: Live): UiNode[] {
  const slots = partSlots(live);
  if (!slots.length) return [];
  const rows: ListRow[] = slots.map((slot) => {
    const tone: Tone = slot.efficiency > 1 ? "on" : slot.efficiency < 1 ? "off" : "idle";
    return {
      label: slot.name,
      value: S.tfs("module.parts.tier", { tier: slot.tier, efficiency: slot.efficiency.toFixed(2) }),
      tone,
    };
  });
  return [Section(`${id}/parts`, S.tfs("module.parts.parts"), [LabeledList(`${id}/parts/list`, rows)])];
}

function machineReadouts(machine: string, live: Live): ListRow[] {
  const rows: ListRow[] = [];
  const isScrubber = live.whole_air !== undefined;
  const isVent = live.release_below_kpa !== undefined;
  const isThermo = live.target_k !== undefined && live.inverted === undefined;
  const isFilter = live.filter !== undefined && !isScrubber;
  const isMixer = live.ratio !== undefined && live.side_kpa !== undefined;

  if (isScrubber) {
    rows.push({ label: S.tfs("ui.scrubber.waste"), value: pressureText(reading(live, "line_kpa"), reading(live, "line_limit_kpa")) });
    const room = reading(live, "tile_kpa");
    rows.push({ label: S.tfs("ui.scrubber.room"), value: typeof room === "number" ? fmtKpa(room, 1) : S.tfs("ui.scrubber.sealed") });
  } else if (isVent) {
    rows.push({ label: S.tfs("ui.pipe.supply_line"), value: pressureText(reading(live, "line_kpa"), reading(live, "line_limit_kpa")) });
    if (live.out_kpa !== undefined) {
      rows.push({ label: S.tfs("ui.pipe.waste_line"), value: pressureText(reading(live, "out_kpa")) });
    }
    const room = reading(live, "tile_kpa");
    rows.push({ label: S.tfs("ui.pipe.room"), value: typeof room === "number" ? fmtKpa(room, 1) : S.tfs("ui.pipe.sealed") });
  } else if (isThermo) {
    const pipeK = reading(live, "in_k");
    const target = numRow(live, "target_k");
    let tone: Tone | undefined = undefined;
    if (typeof pipeK === "number" && target) {
      tone = Math.abs(pipeK - target.value) <= 0.5 ? "idle" : pipeK < target.value ? "off" : "on";
    }
    rows.push({
      label: S.tfs("ui.pipe.pipe_temp"),
      value: typeof pipeK === "number" ? fmtK(pipeK) : S.tfs("ui.pipe.line_none"),
      ...(tone ? { tone } : {}),
    });
    rows.push({ label: S.tfs("ui.pipe.line_pressure"), value: pressureText(reading(live, "in_kpa")) });
  } else if (isFilter) {
    rows.push({ label: S.tfs("ui.pipe.input"), value: pressureText(reading(live, "in_kpa")) });
    rows.push({ label: S.tfs("ui.pipe.filtered"), value: pressureText(reading(live, "side_kpa"), reading(live, "line_limit_kpa")) });
    rows.push({ label: S.tfs("ui.pipe.pass"), value: pressureText(reading(live, "out_kpa"), reading(live, "line_limit_kpa")) });
  } else if (isMixer) {
    const ratio = numRow(live, "ratio");
    if (ratio) {
      const back = Math.round(ratio.value * 100);
      rows.push({ label: S.tfs("ui.pipe.mix"), value: S.tfs("ui.pipe.mix_split", { back, side: 100 - back }) });
    }
    rows.push({ label: S.tfs("ui.pipe.back"), value: pressureText(reading(live, "in_kpa")) });
    rows.push({ label: S.tfs("ui.pipe.side"), value: pressureText(reading(live, "side_kpa")) });
    rows.push({ label: S.tfs("ui.pipe.outlet"), value: pressureText(reading(live, "out_kpa"), reading(live, "line_limit_kpa")) });
  } else if (live.tile_kpa !== undefined) {
    rows.push({ label: S.tfs("ui.pipe.pipe"), value: pressureText(reading(live, "line_kpa")) });
    const room = reading(live, "tile_kpa");
    rows.push({ label: S.tfs("ui.pipe.room"), value: typeof room === "number" ? fmtKpa(room, 1) : S.tfs("ui.pipe.sealed") });
  } else {
    if (live.in_kpa !== undefined) rows.push({ label: S.tfs("ui.pipe.input"), value: pressureText(reading(live, "in_kpa")) });
    if (live.out_kpa !== undefined) rows.push({ label: S.tfs("ui.pipe.output"), value: pressureText(reading(live, "out_kpa")) });
    if (live.in_k !== undefined) {
      const val = reading(live, "in_k");
      rows.push({ label: S.tfs("ui.pipe.input_temp"), value: typeof val === "number" ? fmtK(val) : S.tfs("ui.pipe.line_none") });
    }
    if (live.out_k !== undefined) {
      const val = reading(live, "out_k");
      rows.push({ label: S.tfs("ui.pipe.output_temp"), value: typeof val === "number" ? fmtK(val) : S.tfs("ui.pipe.line_none") });
    }
  }

  const overclocked = switched(live, "overclocked");
  if (overclocked !== undefined) {
    rows.push({
      label: S.tfs("ui.pipe.limiters"),
      value: S.tfs(overclocked ? "ui.pipe.limiters_defeated" : "ui.pipe.limiters_engaged"),
      tone: overclocked ? "off" : "on",
    });
  }
  const powered = reading(live, "powered");
  if (typeof powered === "boolean") {
    rows.push({
      label: S.tfs("ui.pipe.supply"),
      value: S.tfs(powered ? "ui.pipe.fed" : "ui.pipe.dead"),
      tone: powered ? "on" : "off",
    });
  }
  const blocked = reading(live, "blocked");
  if (blocked === "fill" || blocked === "pressure") {
    rows.push({ label: S.tfs("ui.scrubber.blocked"), value: S.tfs(`ui.scrubber.blocked_${blocked}`), tone: "off" });
  }
  void machine;
  return rows;
}

function renderPipeControls(
  id: string,
  sender: PipeSender,
  machine: string,
  live: Live,
  active: boolean,
  compact: boolean,
): UiNode[] {
  const on = switched(live, "on");
  const words = switchWords(machine, live);
  const isScrubber = live.whole_air !== undefined;
  const isVent = live.release_below_kpa !== undefined;
  const isThermo = live.target_k !== undefined && live.inverted === undefined;
  const isMixer = live.ratio !== undefined && live.side_kpa !== undefined;
  const isPressureValve = machine === "pressure_valve"
    || (!isVent && !isMixer && (numRow(live, "target_kpa")?.max ?? 0) > 5000);

  const headChildren: UiNode[] = [];
  if (on !== undefined) {
    headChildren.push(row(`${id}/toggle/on`, [
      text(`${id}/toggle/on/state`, S.tfs(on ? words.onState : words.offState), ["grow", "list-label"]),
      press(`${id}/toggle/on/switch`, S.tfs(on ? words.onAction : words.offAction), sender.toggle("on"), {
        variant: on ? "selected" : "primary",
        disabled: !active,
      }),
    ], { cls: ["list-row"] }));
  }
  const inverted = switched(live, "inverted");
  if (inverted !== undefined) {
    headChildren.push(row(`${id}/toggle/inverted`, [
      text(`${id}/toggle/inverted/label`, S.tfs("ui.pipe.sensor"), ["grow", "list-label"]),
      press(
        `${id}/toggle/inverted/switch`,
        S.tfs(inverted ? "ui.pipe.sensor_reversed" : "ui.pipe.sensor_normal"),
        sender.toggle("inverted"),
        { variant: inverted ? "selected" : "ghost", disabled: !active },
      ),
    ], { cls: ["list-row"] }));
  }
  if (isThermo) headChildren.push(...thermoGauge(id, live));
  else if (isScrubber || isVent) headChildren.push(...lineGauge(id, live));
  const readouts = machineReadouts(machine, live);
  if (readouts.length) headChildren.push(LabeledList(`${id}/readouts`, readouts));

  const nodes: UiNode[] = compact
    ? headChildren
    : [Section(`${id}/machine`, S.tfs(words.heading), headChildren)];

  const reach = serviceRow(id, sender, live, active);
  if (reach.length) {
    nodes.push(compact ? reach[0]! : Section(`${id}/reach`, S.tfs("ui.scrubber.reach"), reach));
  }

  if (live.filter !== undefined || live.whole_air !== undefined) {
    const rosterNodes = gasRoster(id, sender, live, active, isScrubber);
    if (rosterNodes.length) {
      nodes.push(compact
        ? Stack(`${id}/roster`, rosterNodes, { dir: "column", gap: 4 })
        : Section(`${id}/roster`, S.tfs("ui.pipe.roster"), rosterNodes));
    }
  }

  const unitKpa = S.tfs("ui.pipe.unit_kpa");
  const unitLps = S.tfs("ui.pipe.unit_lps");
  const unitK = S.tfs("ui.pipe.unit_k");
  const unitPct = S.tfs("ui.pipe.unit_pct");

  const targetKpa = numRow(live, "target_kpa");
  if (targetKpa) {
    const labelKey = isVent
      ? "ui.pipe.hold_at"
      : isPressureValve
        ? "ui.pipe.trip_pressure"
        : "ui.pipe.target_pressure";
    nodes.push(dialNode(id, sender, "target_kpa", S.tfs(labelKey), unitKpa, targetKpa, active));
  }
  const releaseBelow = numRow(live, "release_below_kpa");
  if (releaseBelow) {
    nodes.push(dialNode(id, sender, "release_below_kpa", S.tfs("ui.pipe.feed_under"), unitKpa, releaseBelow, active));
  }
  const siphonAbove = numRow(live, "siphon_above_kpa");
  if (siphonAbove) {
    nodes.push(dialNode(id, sender, "siphon_above_kpa", S.tfs("ui.pipe.empty_over"), unitKpa, siphonAbove, active));
  }
  const rate = numRow(live, "rate_lps");
  if (rate) {
    nodes.push(dialNode(id, sender, "rate_lps", S.tfs("ui.pipe.transfer_rate"), unitLps, rate, active));
  }
  const floor = numRow(live, "floor_kpa");
  if (floor) {
    nodes.push(dialNode(id, sender, "floor_kpa", S.tfs("ui.scrubber.stop_at"), unitKpa, floor, active));
  }
  const targetK = numRow(live, "target_k");
  if (targetK) {
    const labelKey = isThermo ? "ui.pipe.thermostat" : "ui.pipe.gate_temperature";
    nodes.push(dialNode(id, sender, "target_k", S.tfs(labelKey), unitK, targetK, active));
  }
  const ratio = numRow(live, "ratio");
  if (ratio) {
    const labelKey = isMixer ? "ui.pipe.mix_ratio" : "ui.pipe.heat_transfer";
    nodes.push(dialNode(id, sender, "ratio", S.tfs(labelKey), unitPct, ratio, active, 100));
  }
  nodes.push(...partsSection(id, live));
  return nodes;
}

/** Local pack-owned pipe machine panel (`kind: "pipe"`). */
export function pipePanelBody(
  id: string,
  doc: DocumentIdentity,
  state: PipePanelState,
  live: Live | undefined,
  active: boolean,
): UiNode[] {
  if (!live) return [text(`${id}/unavailable`, S.tfs("ui.document.unavailable"), ["notice"])];
  const controller = reading(live, "controller");
  const settable = active && typeof controller !== "string";
  const sender: PipeSender = {
    toggle: (field) => documentAction(doc, field, {}),
    choice: (field, value) => scriptAction(doc, field, value),
    set: (field, value) => scriptAction(doc, field, value),
  };
  return [
    ...(typeof controller === "string"
      ? [text(`${id}/controlled`, S.tfs("ui.pipe.controlled_from", { address: controller }), ["notice"])]
      : []),
    ...renderPipeControls(id, sender, state.machine, live, settable, false),
  ];
}

/** Remote endpoint controls inside a Controls workspace card (`live.linked`). */
export function linkedPipeBody(
  id: string,
  doc: DocumentIdentity,
  linked: LinkedLiveEntry,
  active: boolean,
): UiNode[] {
  const sender: PipeSender = {
    toggle: (field) => scriptAction(doc, "remote_toggle", `${linked.address}/${field}`),
    choice: (field, value) => scriptAction(doc, "remote_choice", `${linked.address}/${field}/${value}`),
    set: (field, value) => scriptAction(doc, "remote_set", `${linked.address}/${field}/${value}`),
  };
  return renderPipeControls(id, sender, "", linked.live, active, true);
}
