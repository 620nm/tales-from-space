// The power panel (content/lib/power/power_panel.luau) for the APC, SMES,
// and gravity battery, drawn from the declared native power properties the
// engine streams beside the view (`live`): battery gauge and readouts,
// load-class channels and main breaker, throttle lamps/breakers/dials,
// gravity field start/stop, and one block per wired cable port.
import type { Json, ListRow, UiNode } from "@lunatic/ui";
import { Gauge, LabeledList, Section, Stack, t } from "@lunatic/ui";
import type { DocumentIdentity, LiveProperty, PowerState } from "../document-model";
import { documentAction, scriptAction } from "../document-action";
import { column, press, row, text } from "../view";
import * as S from "../strings";
import { rangeDial } from "./range-dial";

type Live = Record<string, LiveProperty>;
type NumberRow = Extract<LiveProperty, { kind: "number" }>;

interface GateRow {
  class: string;
  delivering: boolean;
}

interface PortRow {
  cell: number;
  layer: number;
  channel: string;
  label: string;
  cell_key?: string;
  mode: string;
  in_w: number;
  out_w: number;
  active?: boolean;
  reserve?: boolean;
}

const PORT_CHANNELS: Record<string, string> = {
  l1: "ui.power.channel_l1",
  l2: "ui.power.channel_l2",
  l3: "ui.power.channel_l3",
};

const PORT_MODES = ["ignore", "input", "output", "bidirectional"] as const;

const reading = (live: Live, key: string): Json | undefined => {
  const row = live[key];
  return row?.kind === "reading" ? row.value : undefined;
};

const switched = (live: Live, key: string): boolean | undefined => {
  const row = live[key];
  return row?.kind === "bool" ? row.value : undefined;
};

const asNumber = (value: Json | undefined): number | undefined =>
  typeof value === "number" && Number.isFinite(value) ? value : undefined;

const numberOrReading = (live: Live, key: string): number | undefined => {
  const row = live[key];
  if (!row) return undefined;
  if (row.kind === "number") return Number.isFinite(row.value) ? row.value : undefined;
  if (row.kind === "reading") return asNumber(row.value);
  return undefined;
};

interface CryoView {
  helium_l?: unknown;
  helium_capacity_l?: unknown;
  has_helium?: unknown;
  temp_k?: unknown;
  capacity_limit_j?: unknown;
  max_capacity_j?: unknown;
  leak_rate_l_s?: unknown;
  time_to_quench_s?: unknown;
  alarm_band?: unknown;
  excess?: unknown;
}

type GravityPowerState = PowerState & { cryo?: CryoView };

const finiteNumber = (value: unknown): number | undefined =>
  typeof value === "number" && Number.isFinite(value) ? value : undefined;

function formatJoules(joules: number, scaleBy: number): string {
  if (scaleBy >= 1_000_000) return S.tfs("ui.power.mj", { value: (joules / 1_000_000).toFixed(2) });
  if (scaleBy >= 1_000) return S.tfs("ui.power.kj", { value: (joules / 1_000).toFixed(1) });
  return S.tfs("ui.power.j", { value: Math.round(joules) });
}

function formatTimeLeft(seconds: number): string {
  const total = Math.max(0, Math.round(seconds));
  if (total >= 60) {
    const min = Math.floor(total / 60);
    const sec = total % 60;
    return S.tfs("ui.power.time_left_min", { min, sec });
  }
  return S.tfs("ui.power.time_left_sec", { sec: total });
}

function storeSection(id: string, live: Live): UiNode[] {
  const cap = numberOrReading(live, "store.capacity_j");
  const charge = numberOrReading(live, "store.charge_j");
  if (cap === undefined || charge === undefined) return [];
  if (cap === 0) {
    return [
      LabeledList(`${id}/store/list`, [
        { label: S.tfs("ui.power.store"), value: S.tfs("ui.power.no_backup") },
      ]),
    ];
  }
  const unlimited = reading(live, "store.unlimited") === true;
  const level = numberOrReading(live, "store.level") ?? (cap > 0 ? charge / cap : 0);
  const share = unlimited ? 1 : Math.max(0, Math.min(1, level));
  const scale = Math.max(cap, charge);
  const stateWord = reading(live, "store.state");
  const stateKey = typeof stateWord === "string" ? `ui.power.state_${stateWord}` : "ui.power.state_flat";
  const rows: ListRow[] = [
    { label: S.tfs("ui.power.stored"), value: formatJoules(charge, scale) },
    {
      label: S.tfs("ui.power.capacity"),
      value: unlimited ? S.tfs("ui.power.unlimited_symbol") : formatJoules(cap, scale),
    },
    { label: S.tfs("ui.power.state"), value: S.tfs(stateKey) },
  ];
  if (unlimited) {
    rows.push({ label: S.tfs("ui.power.supply"), value: S.tfs("ui.power.supply_unlimited") });
  }
  return [
    Section(`${id}/store`, S.tfs("ui.power.store"), [
      Gauge(`${id}/store/gauge`, share, { tone: share >= 0.99 ? "on" : share > 0.2 ? "idle" : "off" }),
      LabeledList(`${id}/store/list`, rows),
    ]),
  ];
}

function cryoSection(id: string, state: PowerState, live: Live): UiNode[] {
  const cryo = (state as GravityPowerState).cryo;
  if (!cryo || typeof cryo !== "object" || Array.isArray(cryo)) return [];
  const heliumL = finiteNumber(cryo.helium_l) ?? 0;
  const heliumCapL = finiteNumber(cryo.helium_capacity_l) ?? 1000;
  const hasHelium = cryo.has_helium === true;
  const tempK = finiteNumber(cryo.temp_k);
  const liveCap = numberOrReading(live, "store.capacity_j") ?? finiteNumber(cryo.capacity_limit_j);
  const maxCap = finiteNumber(cryo.max_capacity_j) ?? liveCap ?? 0;
  const leakRate = finiteNumber(cryo.leak_rate_l_s) ?? 0;
  const timeLeft = finiteNumber(cryo.time_to_quench_s);
  const excess = cryo.excess === true;
  const fillShare = heliumCapL > 0 ? Math.max(0, Math.min(1, heliumL / heliumCapL)) : 0;
  const gaugeTone = excess || leakRate > 0 || !hasHelium || fillShare < 0.2
    ? "off"
    : fillShare >= 0.5
      ? "on"
      : "idle";
  const rows: ListRow[] = [
    {
      label: S.tfs("ui.power.helium"),
      value: hasHelium
        ? S.tfs("ui.power.helium_amount", { liters: heliumL.toFixed(1), max: Math.round(heliumCapL) })
        : S.tfs("ui.power.helium_empty"),
    },
    {
      label: S.tfs("ui.power.helium_temp"),
      value: hasHelium && tempK !== undefined
        ? S.tfs("ui.power.kelvin", { value: tempK.toFixed(2) })
        : S.tfs("ui.power.cryo_dry"),
    },
  ];
  if (liveCap !== undefined) {
    rows.push({
      label: S.tfs("ui.power.live_limit"),
      value: formatJoules(liveCap, Math.max(liveCap, maxCap)),
    });
  }
  if (leakRate > 0) {
    rows.push({
      label: S.tfs("ui.power.leak"),
      value: S.tfs("ui.power.leak_rate", { rate: leakRate.toFixed(1) }),
    });
  }
  const timeText = excess || timeLeft === 0
    ? S.tfs("ui.power.quench_imminent")
    : timeLeft !== undefined
      ? formatTimeLeft(timeLeft)
      : S.tfs("ui.power.time_left_safe");
  rows.push({ label: S.tfs("ui.power.time_left"), value: timeText });
  return [
    Section(`${id}/cryo`, S.tfs("ui.power.cryo"), [
      Gauge(`${id}/cryo/gauge`, fillShare, { tone: gaugeTone }),
      LabeledList(`${id}/cryo/list`, rows),
    ]),
  ];
}

function gateRows(value: Json | undefined): GateRow[] {
  if (!Array.isArray(value)) return [];
  const out: GateRow[] = [];
  for (const item of value) {
    if (item && typeof item === "object" && !Array.isArray(item)) {
      const rec = item as Record<string, Json>;
      if (typeof rec.class === "string" && typeof rec.delivering === "boolean") {
        out.push({ class: rec.class, delivering: rec.delivering });
      }
    }
  }
  return out;
}

function gatesSection(id: string, doc: DocumentIdentity, live: Live, active: boolean): UiNode[] {
  const master = switched(live, "gates.master");
  const classes = gateRows(reading(live, "gates.delivering"));
  if (master === undefined && classes.length === 0) return [];
  const children: UiNode[] = [];
  if (classes.length > 0) {
    children.push(
      LabeledList(
        `${id}/gates/classes`,
        classes.map((entryRow): ListRow => ({
          label: entryRow.class,
          value: S.tfs(entryRow.delivering ? "ui.power.gate_fed" : "ui.power.gate_shed"),
        })),
      ),
    );
  }
  if (master !== undefined) {
    children.push(
      row(
        `${id}/gates_master`,
        [
          text(`${id}/gates_master/label`, S.tfs("ui.power.master"), ["grow", "list-label"]),
          press(
            `${id}/gates_master/toggle`,
            S.tfs(master ? "ui.power.breaker_closed" : "ui.power.breaker_open"),
            documentAction(doc, "gates_master", {}),
            { variant: master ? "selected" : "default", disabled: !active },
          ),
        ],
        { cls: ["list-row"] },
      ),
    );
  }
  return [Section(`${id}/gates`, S.tfs("ui.power.gates"), children)];
}

function dial(
  id: string,
  doc: DocumentIdentity,
  key: string,
  label: string,
  unit: string,
  limit: NumberRow,
  active: boolean,
): UiNode {
  const max = typeof limit.max === "number" ? limit.max : undefined;
  const step = limit.step ?? (max !== undefined ? Math.max(1, Math.round(max / 8)) : 1);
  const places = limit.decimals ?? 0;
  return rangeDial(`${id}/${key}`, {
    label,
    value: limit.value,
    min: limit.min,
    max: limit.max,
    step,
    decimals: places,
    unit,
    scale: "logit",
    disabled: !active,
    onCommit: (to) => scriptAction(doc, key, to.toFixed(places)),
  });
}

function throttlesSection(id: string, doc: DocumentIdentity, live: Live, active: boolean): UiNode[] {
  const inputOn = switched(live, "input_on");
  const outputOn = switched(live, "output_on");
  const inputLimit = live.input_limit_w;
  const outputLimit = live.output_limit_w;
  if (inputOn === undefined && outputOn === undefined && inputLimit === undefined && outputLimit === undefined) {
    return [];
  }
  const took = reading(live, "store.took") === true;
  const gave = reading(live, "store.gave") === true;
  const lineKey = (closed: boolean, flowing: boolean): string =>
    !closed ? "ui.power.line_breaker_open" : flowing ? "ui.power.line_flowing" : "ui.power.line_idle";
  const children: UiNode[] = [];
  const lamps: ListRow[] = [];
  if (inputOn !== undefined) {
    lamps.push({ label: S.tfs("ui.power.input"), value: S.tfs(lineKey(inputOn, took)) });
  }
  if (outputOn !== undefined) {
    lamps.push({ label: S.tfs("ui.power.output"), value: S.tfs(lineKey(outputOn, gave)) });
  }
  if (lamps.length > 0) {
    children.push(LabeledList(`${id}/throttles/status`, lamps));
  }
  if (inputOn !== undefined) {
    children.push(
      row(
        `${id}/input_on`,
        [
          text(`${id}/input_on/label`, S.tfs("ui.power.input_breaker"), ["grow", "list-label"]),
          press(
            `${id}/input_on/toggle`,
            S.tfs(inputOn ? "ui.power.breaker_closed" : "ui.power.breaker_open"),
            documentAction(doc, "input_on", {}),
            { variant: inputOn ? "selected" : "default", disabled: !active },
          ),
        ],
        { cls: ["list-row"] },
      ),
    );
  }
  if (outputOn !== undefined) {
    children.push(
      row(
        `${id}/output_on`,
        [
          text(`${id}/output_on/label`, S.tfs("ui.power.output_breaker"), ["grow", "list-label"]),
          press(
            `${id}/output_on/toggle`,
            S.tfs(outputOn ? "ui.power.breaker_closed" : "ui.power.breaker_open"),
            documentAction(doc, "output_on", {}),
            { variant: outputOn ? "selected" : "default", disabled: !active },
          ),
        ],
        { cls: ["list-row"] },
      ),
    );
  }
  const unitW = S.tfs("ui.power.unit_w");
  if (inputLimit?.kind === "number") {
    children.push(dial(id, doc, "input_limit_w", S.tfs("ui.power.input_level"), unitW, inputLimit, active));
  }
  if (outputLimit?.kind === "number") {
    children.push(dial(id, doc, "output_limit_w", S.tfs("ui.power.output_level"), unitW, outputLimit, active));
  }
  return [Section(`${id}/throttles`, S.tfs("ui.power.throttles"), children)];
}

function gravitySection(id: string, doc: DocumentIdentity, state: PowerState, live: Live, active: boolean): UiNode[] {
  if (state.gravity_controls !== true) return [];
  const effective = reading(live, "gravity_source.effective");
  const children: UiNode[] = [];
  if (typeof effective === "boolean") {
    children.push(
      LabeledList(`${id}/field/status`, [
        {
          label: S.tfs("ui.power.field_state"),
          value: S.tfs(effective ? "ui.power.field_on" : "ui.power.field_off"),
        },
      ]),
    );
  }
  children.push(
    Stack(
      `${id}/field/actions`,
      [
        press(`${id}/action/start`, S.tfs("action.grav_smes.start"), documentAction(doc, "start", {}), {
          variant: "primary",
          disabled: !active,
        }),
        press(`${id}/action/stop`, S.tfs("action.grav_smes.stop"), documentAction(doc, "stop", {}), {
          variant: "default",
          disabled: !active,
        }),
      ],
      { gap: 6 },
    ),
  );
  return [Section(`${id}/field`, S.tfs("ui.power.field"), children)];
}

function portRows(value: Json | undefined): PortRow[] {
  if (!Array.isArray(value)) return [];
  const out: PortRow[] = [];
  for (const item of value) {
    if (item && typeof item === "object" && !Array.isArray(item)) {
      const rec = item as Record<string, Json>;
      if (
        typeof rec.cell === "number"
        && typeof rec.layer === "number"
        && typeof rec.channel === "string"
        && typeof rec.label === "string"
        && typeof rec.mode === "string"
        && typeof rec.in_w === "number"
        && typeof rec.out_w === "number"
      ) {
        out.push({
          cell: rec.cell,
          layer: rec.layer,
          channel: rec.channel,
          label: rec.label,
          cell_key: typeof rec.cell_key === "string" ? rec.cell_key : undefined,
          mode: rec.mode,
          in_w: rec.in_w,
          out_w: rec.out_w,
          active: typeof rec.active === "boolean" ? rec.active : undefined,
          reserve: typeof rec.reserve === "boolean" ? rec.reserve : undefined,
        });
      }
    }
  }
  return out;
}

const ENGINE_CELL_KEY = /^engine\.cell\.[a-z0-9_]+$/;

function portSideLabel(cellKey: string | undefined): string | undefined {
  if (!cellKey || !ENGINE_CELL_KEY.test(cellKey)) return undefined;
  const cell = t(cellKey);
  return cell && cell !== cellKey ? cell : undefined;
}

function portLineLabel(slot: PortRow): string {
  if (Object.hasOwn(PORT_CHANNELS, slot.channel)) {
    return S.tfs(PORT_CHANNELS[slot.channel]);
  }
  const fallback = slot.label.trim();
  return fallback || slot.channel;
}

function portFlow(slot: PortRow): { text: string; cls: string } {
  const inW = Math.round(slot.in_w);
  const outW = Math.round(slot.out_w);
  if (inW > 0 && inW >= outW) {
    return {
      text: S.tfs("ui.power.flow_in", { watts: inW }),
      cls: "power-line-flow-in",
    };
  }
  if (outW > 0) {
    return {
      text: S.tfs("ui.power.flow_out", { watts: outW }),
      cls: "power-line-flow-out",
    };
  }
  if (slot.active === false || slot.mode === "ignore") {
    return {
      text: S.tfs("ui.power.dead"),
      cls: "power-line-flow-dead",
    };
  }
  return {
    text: S.tfs("ui.power.flow_idle"),
    cls: "power-line-flow-dead",
  };
}

function portCard(id: string, doc: DocumentIdentity, slot: PortRow, active: boolean): UiNode {
  const base = `${id}/port/${slot.cell}/${slot.layer}`;
  const flow = portFlow(slot);
  const controls: UiNode[] = [
    row(
      `${base}/modes`,
      PORT_MODES.map((mode) =>
        press(
          `${base}/mode/${mode}`,
          S.tfs(`ui.power.mode_${mode}`),
          scriptAction(doc, "port_mode", `${slot.cell}.${slot.layer}:${mode}`),
          {
            variant: slot.mode === mode ? "selected" : "default",
            cls: ["power-line-btn"],
            disabled: !active || slot.mode === mode,
          },
        ),
      ),
      { cls: ["power-line-modes"] },
    ),
  ];
  if (slot.reserve !== undefined) {
    controls.push(
      press(
        `${base}/reserve`,
        S.tfs(slot.reserve ? "ui.power.rsv_fed" : "ui.power.rsv_dark"),
        scriptAction(doc, "port_reserve", `${slot.cell}.${slot.layer}`),
        {
          variant: slot.reserve ? "selected" : "default",
          cls: ["power-line-btn", "power-line-reserve"],
          disabled: !active,
        },
      ),
    );
  }
  return column(
    base,
    [
      row(
        `${base}/head`,
        [
          text(`${base}/title`, portLineLabel(slot), ["power-line-label"]),
          text(`${base}/flow`, flow.text, [flow.cls]),
        ],
        { cls: ["power-line-head"] },
      ),
      row(`${base}/controls`, controls, { cls: ["power-line-controls"] }),
    ],
    { cls: ["power-line-card"] },
  );
}

interface PortGroup {
  cell: number;
  sideLabel: string | undefined;
  slots: PortRow[];
}

function groupPorts(slots: PortRow[]): PortGroup[] {
  const groups: PortGroup[] = [];
  const byCell = new Map<number, PortGroup>();
  for (const slot of slots) {
    const sideLabel = portSideLabel(slot.cell_key);
    if (sideLabel === undefined) {
      groups.push({ cell: slot.cell, sideLabel: undefined, slots: [slot] });
      continue;
    }
    let group = byCell.get(slot.cell);
    if (!group) {
      group = { cell: slot.cell, sideLabel, slots: [] };
      byCell.set(slot.cell, group);
      groups.push(group);
    }
    group.slots.push(slot);
  }
  return groups;
}

function portSections(id: string, doc: DocumentIdentity, live: Live, active: boolean): UiNode[] {
  const nodes: UiNode[] = [];
  for (const group of groupPorts(portRows(reading(live, "ports")))) {
    if (group.sideLabel !== undefined) {
      nodes.push(text(`${id}/port-side/${group.cell}`, group.sideLabel, ["power-side-heading"]));
    }
    for (const slot of group.slots) {
      nodes.push(portCard(id, doc, slot, active));
    }
  }
  return nodes;
}

export function powerBody(
  id: string,
  doc: DocumentIdentity,
  state: PowerState,
  live: Live | undefined,
  active: boolean,
): UiNode[] {
  if (!live) return [text(`${id}/unavailable`, S.tfs("ui.document.unavailable"), ["notice"])];
  return [
    ...storeSection(id, live),
    ...cryoSection(id, state, live),
    ...gatesSection(id, doc, live, active),
    ...throttlesSection(id, doc, live, active),
    ...gravitySection(id, doc, state, live, active),
    ...portSections(id, doc, live, active),
  ];
}
