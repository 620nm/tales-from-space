// Research Server Rack window (`content/lib/research/server_rack.luau`):
// summary power/cooling readouts, ten click+drag bay slots (non-insert drop
// targets with arrow-key fallback), and expandable per-bay controls.
import type { ListRow, Tone, UiEvent, UiNode } from "@lunatic/ui";
import { IconButton, LabeledList, Section, Stack, color } from "@lunatic/ui";
import { scriptAction } from "../document-action";
import type {
  DocumentIdentity,
  LiveProperty,
  PanelDocument,
  ServerRackBay,
  ServerRackDepartment,
  ServerRackState,
} from "../document-model";
import * as S from "../strings";
import { bind, bindsMainHud, press, row, text } from "../view";
import { formatDialValue, rangeDial } from "./range-dial";

type Live = Record<string, LiveProperty>;

const selectedBayByDoc = new Map<string, number>();

const docKey = (prefix: string, doc: DocumentIdentity): string => `${prefix}/${doc.id}/${doc.generation}`;

export function retainServerRackState(open: readonly PanelDocument[], prefix: string): void {
  const keep = new Set(open.map((doc) => docKey(prefix, doc)));
  const scopePrefix = `${prefix}/`;
  for (const key of selectedBayByDoc.keys()) {
    if (key.startsWith(scopePrefix) && !keep.has(key)) {
      selectedBayByDoc.delete(key);
    }
  }
}

export function sweepRemoteServerRackState(activePrefix: string | null): void {
  const keepPrefix = activePrefix ? `${activePrefix}/` : null;
  for (const key of selectedBayByDoc.keys()) {
    if (key.startsWith("remote/") && (!keepPrefix || !key.startsWith(keepPrefix))) {
      selectedBayByDoc.delete(key);
    }
  }
}

function liveNumber(live: Live | undefined, key: string, fallback: number): number {
  const prop = live?.[key];
  if (prop?.kind === "reading" && typeof prop.value === "number") return prop.value;
  if (prop?.kind === "number" && typeof prop.value === "number") return prop.value;
  return fallback;
}

function sourceBayFrom(sourceId: string | undefined): number | undefined {
  if (!sourceId) return undefined;
  const match = /\/bay\/(\d+)\/slot$/.exec(sourceId);
  if (!match) return undefined;
  const parsed = Number(match[1]);
  return Number.isInteger(parsed) && parsed >= 1 && parsed <= 10 ? parsed : undefined;
}

function bayStatusKey(bay: ServerRackBay, powered: boolean): string {
  if (!powered) return "module.server_rack.status_unpowered";
  if (bay.tripped) return "module.server_rack.status_tripped";
  if (!bay.on) return "module.server_rack.status_off";
  if ((bay.temp_c ?? 0) >= 110) return "module.server_rack.status_hot";
  if (bay.heat_throttled) return "module.server_rack.status_heat_throttled";
  if (bay.power_throttled) return "module.server_rack.status_power_throttled";
  const clock = bay.clock ?? 100;
  if (clock < 100) return "module.server_rack.status_underclocked";
  if (clock > 100) return "module.server_rack.status_overclocked";
  return "module.server_rack.status_nominal";
}

function headerTone(satisfaction: number, powered: boolean): Tone {
  if (!powered) return "off";
  if (satisfaction < 0.999) return "idle";
  return "on";
}

function formatChanger(raw: string | null | undefined): string {
  const trimmed = typeof raw === "string" ? raw.trim() : "";
  if (!trimmed) return S.tfs("research.rack.changer_none");
  if (trimmed.startsWith("lunatic/tfs:")) return S.word(trimmed);
  return trimmed;
}

function departmentHex(
  rawHex: string | null | undefined,
  deptId?: string | null,
  departments?: readonly ServerRackDepartment[],
): string | undefined {
  const direct = typeof rawHex === "string" ? color(rawHex) : undefined;
  if (direct) return direct;
  if (deptId && departments) {
    const match = departments.find((dept) => dept.id === deptId);
    if (match && typeof match.hex === "string") return color(match.hex);
  }
  return undefined;
}

function bayDetail(
  id: string,
  doc: DocumentIdentity,
  bay: ServerRackBay,
  departments: ServerRackDepartment[],
  active: boolean,
): UiNode {
  const bayStr = String(bay.bay);
  const controls: UiNode[] = [];
  if (bay.tripped) {
    controls.push(
      row(`${id}/reset-row`, [
        text(`${id}/reset-label`, S.tfs("module.server_rack.tripped"), ["grow", "list-label"]),
        press(`${id}/reset`, S.tfs("module.server_rack.reset"), scriptAction(doc, "reset", bayStr), {
          variant: "primary",
          disabled: !active,
        }),
      ], { cls: ["list-row"] }),
    );
  }
  controls.push(
    row(`${id}/power-row`, [
      text(`${id}/power-label`, S.tfs("module.server_rack.power"), ["grow", "list-label"]),
      press(
        `${id}/toggle`,
        S.tfs(bay.on ? "module.server_rack.power_on" : "module.server_rack.power_off"),
        scriptAction(doc, "toggle", bayStr),
        { variant: bay.on ? "selected" : "default", disabled: !active || !!bay.tripped },
      ),
    ], { cls: ["list-row"] }),
  );
  controls.push(
    rangeDial(`${id}/clock`, {
      label: S.tfs("module.server_rack.clock"),
      value: bay.clock ?? 100,
      min: 50,
      max: 150,
      step: 1,
      decimals: 0,
      unit: "%",
      disabled: !active,
      onCommit: (to) => scriptAction(doc, "clock", `${bayStr}:${formatDialValue(to)}`),
    }),
  );
  controls.push(
    rangeDial(`${id}/share`, {
      label: S.tfs("research.rack.ai_share"),
      value: bay.ai_share ?? 0,
      min: 0,
      max: 100,
      step: 5,
      decimals: 0,
      unit: "%",
      disabled: !active,
      onCommit: (to) => scriptAction(doc, "share", `${bayStr}:${formatDialValue(to)}`),
    }),
  );
  controls.push(
    row(`${id}/efficiency-row`, [
      text(`${id}/efficiency-label`, S.tfs("research.rack.efficiency"), ["grow", "list-label"]),
      text(
        `${id}/efficiency-val`,
        S.tfs("research.rack.efficiency_value", {
          percent: Math.round(bay.efficiency_pct ?? bay.effective_pct ?? 0),
          fraction: (bay.fraction ?? 0).toFixed(2),
        }),
        ["list-value"],
      ),
    ], { cls: ["list-row"] }),
  );
  controls.push(
    row(`${id}/changer-row`, [
      text(`${id}/changer-label`, S.tfs("research.rack.last_changer"), ["grow", "list-label"]),
      text(`${id}/changer-val`, formatChanger(bay.last_changer), ["list-value"]),
    ], { cls: ["list-row"] }),
  );
  controls.push(
    Section(`${id}/dept`, S.tfs("module.server_rack.department"), [
      Stack(
        `${id}/dept/grid`,
        departments.map((dept) => {
          const swatchId = `${id}/dept/${dept.id}`;
          const selected = bay.dept === dept.id;
          const swatchHex = departmentHex(dept.hex);
          return {
            id: swatchId,
            type: "button" as const,
            label: S.tfs(dept.label_key.replace(/^lunatic\/tfs:/, "")),
            class: selected ? ["power-line-btn", "btn-selected"] : ["power-line-btn"],
            disabled: !active,
            event: bind(swatchId, scriptAction(doc, "dept", `${bayStr}:${dept.id}`)),
            ...(swatchHex
              // theme-lint: allow
              ? { style: { borderLeft: { width: 4, style: "solid" as const, color: swatchHex } } }
              : {}),
          };
        }),
        { dir: "row", gap: 4, wrap: true },
      ),
    ]),
  );
  controls.push(
    row(`${id}/eject-row`, [
      text(
        `${id}/temp-label`,
        S.tfs("module.server_rack.temperature"),
        ["grow", "list-label"],
      ),
      text(
        `${id}/temp-val`,
        S.tfs("module.server_rack.temp_value", { temp_c: (bay.temp_c ?? 20).toFixed(1) }),
        ["list-value"],
      ),
      press(`${id}/eject`, S.tfs("module.server_rack.eject"), scriptAction(doc, "eject", bayStr), {
        variant: "default",
        disabled: !active,
      }),
    ], { cls: ["list-row"] }),
  );
  return Stack(`${id}/detail`, controls, { dir: "column", gap: 4, cls: ["power-line-card"] });
}

export function serverRackBody(
  id: string,
  doc: DocumentIdentity,
  state: ServerRackState,
  live: Live | undefined,
  active: boolean,
): UiNode[] {
  const demandW = liveNumber(live, "draw_w", state.demand_w);
  const deliveredW = liveNumber(live, "delivered_w", state.delivered_w);
  const satisfaction = liveNumber(live, "power_satisfaction", state.satisfaction);
  const powered = state.powered || satisfaction > 0;
  const linkedCoreMac = typeof state.linked_core_mac === "string" ? state.linked_core_mac.trim() : "";
  const rows: ListRow[] = [
    {
      label: S.tfs("module.server_rack.demand"),
      value: S.tfs("module.server_rack.watt_value", { watts: Math.round(demandW) }),
    },
    {
      label: S.tfs("module.server_rack.delivered"),
      value: S.tfs("module.server_rack.watt_value", { watts: Math.round(deliveredW) }),
      tone: headerTone(satisfaction, powered),
    },
    {
      label: S.tfs("module.server_rack.satisfaction"),
      value: S.tfs("module.server_rack.percent_value", { percent: Math.round(satisfaction * 100) }),
      tone: headerTone(satisfaction, powered),
    },
    {
      label: S.tfs("module.server_rack.heat_sink"),
      value: S.tfs(`module.server_rack.sink.${state.heat_sink}`),
      tone: state.heat_sink === "none" ? "off" : "on",
    },
    {
      label: S.tfs("research.rack.linked_core"),
      value: linkedCoreMac || S.tfs("research.rack.core_unlinked"),
      tone: linkedCoreMac ? "on" : "off",
    },
  ];
  const endpoint = {
    group: `${doc.id}:rack_bays`,
    binding: { document: doc.id, generation: doc.generation },
  };
  const selectedBay = selectedBayByDoc.get(id);
  const allowDrag = active && bindsMainHud();
  const bays = Array.isArray(state.bays) ? state.bays : [];
  const departments = Array.isArray(state.departments) ? state.departments : [];

  const bayNodes: UiNode[] = bays.map((bay) => {
    const bayId = `${id}/bay/${bay.bay}`;
    const slotId = `${bayId}/slot`;
    const isSelected = bay.occupied && selectedBay === bay.bay;
    const handleDrop = (e: UiEvent) => {
      if (e.type === "drop") {
        const fromBay = sourceBayFrom(e.drop?.source);
        if (fromBay !== undefined && fromBay !== bay.bay) {
          return scriptAction(doc, "move", `${fromBay}:${bay.bay}`);
        }
        return undefined;
      }
      if (bay.occupied) {
        if (selectedBayByDoc.get(id) === bay.bay) selectedBayByDoc.delete(id);
        else selectedBayByDoc.set(id, bay.bay);
      }
      return undefined;
    };
    const slotLabel = bay.occupied
      ? `${S.tfs("module.server_rack.bay_label", { bay: bay.bay })} · ${S.tfs("module.server_rack.bay_summary", {
        clock: Math.round(bay.effective_pct ?? bay.clock ?? 100),
        temp_c: Math.round(bay.temp_c ?? 20),
        status: S.tfs(bayStatusKey(bay, powered)),
      })}`
      : `${S.tfs("module.server_rack.bay_label", { bay: bay.bay })} · ${S.tfs("module.server_rack.bay_empty")}`;

    const bayHex = bay.occupied ? departmentHex(bay.dept_hex, bay.dept, departments) : undefined;
    const slotButton: UiNode = {
      id: slotId,
      type: "button",
      label: slotLabel,
      class: bay.occupied
        ? (isSelected ? ["power-line-btn", "btn-selected", "grow"] : ["power-line-btn", "grow"])
        : ["power-line-btn", "grow"],
      disabled: !active,
      event: bind(slotId, handleDrop),
      ...(allowDrag
        ? bay.occupied
          ? { dragSource: endpoint, dropTarget: endpoint }
          : { dropTarget: endpoint }
        : {}),
      ...(bayHex
        // theme-lint: allow
        ? { style: { borderLeft: { width: 4, style: "solid" as const, color: bayHex } } }
        : {}),
    };

    const rowChildren: UiNode[] = [slotButton];
    if (bay.occupied) {
      rowChildren.push(
        IconButton(
          `${bayId}/up`,
          "\u2191",
          S.tfs("ui.device.move_up", { name: S.tfs("module.server_rack.bay_label", { bay: bay.bay }) }),
          {
            event: bind(`${bayId}/up`, scriptAction(doc, "move", `${bay.bay}:${bay.bay - 1}`)),
            disabled: !active || bay.bay <= 1,
          },
        ),
        IconButton(
          `${bayId}/down`,
          "\u2193",
          S.tfs("ui.device.move_down", { name: S.tfs("module.server_rack.bay_label", { bay: bay.bay }) }),
          {
            event: bind(`${bayId}/down`, scriptAction(doc, "move", `${bay.bay}:${bay.bay + 1}`)),
            disabled: !active || bay.bay >= 10,
          },
        ),
      );
    } else {
      rowChildren.push(
        press(
          `${bayId}/insert`,
          S.tfs("module.server_rack.insert"),
          scriptAction(doc, "insert", String(bay.bay)),
          { variant: "default", disabled: !active },
        ),
      );
    }
    const items: UiNode[] = [
      Stack(`${bayId}/row`, rowChildren, { dir: "row", gap: 4, align: "center", cls: ["list-row"] }),
    ];
    if (isSelected) {
      items.push(bayDetail(bayId, doc, bay, departments, active));
    }
    return Stack(bayId, items, { dir: "column", gap: 2 });
  });

  return [
    LabeledList(`${id}/readouts`, rows),
    Stack(`${id}/bays`, bayNodes, { dir: "column", gap: 4 }),
  ];
}
