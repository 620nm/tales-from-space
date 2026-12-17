// The power panel (content/lib/power/power_panel.luau) for the APC, SMES,
// and gravity battery, drawn from the declared native power properties the
// engine streams beside the view (`live`): battery gauge and readouts,
// load-class channels and main breaker, throttle lamps/breakers/dials,
// gravity field start/stop, and one block per wired cable port.
import type { Json, ListRow, UiNode } from "@lunatic/ui";
import { Gauge, LabeledList, Section, Stack, t } from "@lunatic/ui";
import type { DocumentIdentity, LiveProperty, PowerState } from "../document-model";
import { documentAction, scriptAction } from "../document-action";
import { entry, press, row, text } from "../view";
import * as S from "../strings";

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

function formatJoules(joules: number, scaleBy: number): string {
  if (scaleBy >= 1_000_000) return S.tfs("ui.power.mj", { value: (joules / 1_000_000).toFixed(2) });
  if (scaleBy >= 1_000) return S.tfs("ui.power.kj", { value: (joules / 1_000).toFixed(1) });
  return S.tfs("ui.power.j", { value: Math.round(joules) });
}

function formatWatts(watts: number): string {
  return S.tfs("ui.power.watts", { value: Math.round(watts) });
}

function storeSection(id: string, live: Live): UiNode[] {
  const cap = asNumber(reading(live, "store.capacity_j"));
  const charge = asNumber(reading(live, "store.charge_j"));
  if (cap === undefined || charge === undefined) return [];
  const unlimited = reading(live, "store.unlimited") === true;
  const level = asNumber(reading(live, "store.level")) ?? (cap > 0 ? charge / cap : 0);
  const share = unlimited ? 1 : Math.max(0, Math.min(1, level));
  const stateWord = reading(live, "store.state");
  const stateKey = typeof stateWord === "string" ? `ui.power.state_${stateWord}` : "ui.power.state_flat";
  const rows: ListRow[] = [
    { label: S.tfs("ui.power.stored"), value: formatJoules(charge, cap) },
    {
      label: S.tfs("ui.power.capacity"),
      value: unlimited ? S.tfs("ui.power.unlimited_symbol") : formatJoules(cap, cap),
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
            { variant: master ? "selected" : "ghost", disabled: !active },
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
  const clamp = (to: number): number => Math.max(limit.min, max !== undefined ? Math.min(max, to) : to);
  const rangeLabel = max !== undefined
    ? S.range(limit.min.toFixed(places), max.toFixed(places), unit)
    : S.rangeFrom(limit.min.toFixed(places), unit);
  const send = (to: number) => scriptAction(doc, key, to.toFixed(places));
  return Stack(
    `${id}/${key}`,
    [
      row(
        `${id}/${key}/head`,
        [
          text(`${id}/${key}/label`, label, ["grow", "list-label"]),
          text(`${id}/${key}/range`, rangeLabel, ["hint"]),
        ],
        { cls: ["list-row"] },
      ),
      Stack(
        `${id}/${key}/controls`,
        [
          press(`${id}/${key}/down`, S.LOWER, send(clamp(limit.value - step)), {
            disabled: !active || limit.value <= limit.min,
          }),
          entry(
            `${id}/${key}/value`,
            limit.value.toFixed(places),
            (typed) => {
              const wanted = Number(typed);
              return Number.isFinite(wanted) ? send(wanted) : undefined;
            },
            { cls: ["num"], disabled: !active, label },
          ),
          press(`${id}/${key}/up`, S.RAISE, send(clamp(limit.value + step)), {
            disabled: !active || (max !== undefined && limit.value >= max),
          }),
        ],
        { align: "center", gap: 4 },
      ),
    ],
    { dir: "column", gap: 4, cls: ["card"] },
  );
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
            { variant: inputOn ? "selected" : "ghost", disabled: !active },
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
            { variant: outputOn ? "selected" : "ghost", disabled: !active },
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
    row(
      `${id}/field/actions`,
      [
        press(`${id}/action/start`, S.tfs("action.grav_smes.start"), documentAction(doc, "start", {}), {
          variant: "primary",
          disabled: !active,
        }),
        press(`${id}/action/stop`, S.tfs("action.grav_smes.stop"), documentAction(doc, "stop", {}), {
          variant: "ghost",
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
          reserve: typeof rec.reserve === "boolean" ? rec.reserve : undefined,
        });
      }
    }
  }
  return out;
}

const ENGINE_CELL_KEY = /^engine\.cell\.[a-z0-9_]+$/;

function portSectionTitle(slot: PortRow): string {
  const channel = Object.hasOwn(PORT_CHANNELS, slot.channel)
    ? S.tfs(PORT_CHANNELS[slot.channel])
    : slot.channel;
  if (slot.cell_key && ENGINE_CELL_KEY.test(slot.cell_key)) {
    const cell = t(slot.cell_key);
    if (cell && cell !== slot.cell_key) {
      return S.tfs("ui.power.port_cell", { channel, cell });
    }
  }
  const fallback = slot.label.trim();
  return slot.cell_key && fallback ? fallback : channel;
}

function portSections(id: string, doc: DocumentIdentity, live: Live, active: boolean): UiNode[] {
  return portRows(reading(live, "ports")).map((slot) => {
    const base = `${id}/port/${slot.cell}/${slot.layer}`;
    const children: UiNode[] = [
      LabeledList(`${base}/flow`, [
        { label: S.tfs("ui.power.port_in"), value: formatWatts(slot.in_w) },
        { label: S.tfs("ui.power.port_out"), value: formatWatts(slot.out_w) },
      ]),
      row(
        `${base}/modes`,
        PORT_MODES.map((mode) =>
          press(
            `${base}/mode/${mode}`,
            S.tfs(`ui.power.mode_${mode}`),
            scriptAction(doc, "port_mode", `${slot.cell}.${slot.layer}:${mode}`),
            { variant: slot.mode === mode ? "selected" : "ghost", disabled: !active || slot.mode === mode },
          ),
        ),
        { gap: 4 },
      ),
    ];
    if (slot.reserve !== undefined) {
      children.push(
        row(
          `${base}/reserve_row`,
          [
            text(`${base}/reserve_label`, S.tfs("ui.power.reserve"), ["grow", "list-label"]),
            press(
              `${base}/reserve`,
              S.tfs(slot.reserve ? "ui.power.reserve_on" : "ui.power.reserve_off"),
              scriptAction(doc, "port_reserve", `${slot.cell}.${slot.layer}`),
              { variant: slot.reserve ? "selected" : "ghost", disabled: !active },
            ),
          ],
          { cls: ["list-row"] },
        ),
      );
    }
    return Section(base, portSectionTitle(slot), children);
  });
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
    ...gatesSection(id, doc, live, active),
    ...throttlesSection(id, doc, live, active),
    ...gravitySection(id, doc, state, live, active),
    ...portSections(id, doc, live, active),
  ];
}
