// Dock machine panels (`content/lib/dock_panel.luau`): plain vessel docks,
// thermostat docks, pipe-backed line docks, and chemical dispensers.
import type { Json, ListRow, Tone, UiNode } from "@lunatic/ui";
import { Choice, ChoiceGrid, LabeledList, Section, Stack } from "@lunatic/ui";
import type {
  DockPanelState,
  DocumentIdentity,
  LiveMatter,
  LiveProperty,
} from "../document-model";
import { documentAction, scriptAction } from "../document-action";
import { matterBlock } from "../matter-block";
import { bind, entry, press, row, text } from "../view";
import * as S from "../strings";
import { actionNodes, partsSection } from "./extras";

type Live = Record<string, LiveProperty>;
type NumberRow = Extract<LiveProperty, { kind: "number" }>;
interface ShelfEntry {
  key: string;
  name: string;
  rest_phase: string;
}

const MAX_INLINE_SHELF = 29;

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

function shelfEntries(live: Live): ShelfEntry[] {
  const raw = reading(live, "mint.shelf");
  if (!Array.isArray(raw)) return [];
  return raw.filter((item): item is ShelfEntry =>
    !!item
    && typeof item === "object"
    && !Array.isArray(item)
    && typeof (item as { key?: unknown }).key === "string"
    && typeof (item as { name?: unknown }).name === "string"
    && typeof (item as { rest_phase?: unknown }).rest_phase === "string"
  );
}

function dialRow(
  id: string,
  doc: DocumentIdentity,
  field: string,
  label: string,
  unit: string,
  dial: NumberRow,
  active: boolean,
): UiNode {
  const max = typeof dial.max === "number" ? dial.max : undefined;
  const step = dial.step ?? 1;
  const places = dial.decimals ?? 0;
  const clamp = (to: number): number =>
    Math.max(dial.min, max !== undefined ? Math.min(max, to) : to);
  const rangeLabel = max !== undefined
    ? S.range(dial.min.toFixed(places), max.toFixed(places), unit)
    : S.rangeFrom(dial.min.toFixed(places), unit);
  const send = (to: number) => scriptAction(doc, field, String(to));
  return Stack(`${id}/set/${field}`, [
    row(`${id}/set/${field}/head`, [
      text(`${id}/set/${field}/label`, label, ["grow", "list-label"]),
      text(`${id}/set/${field}/range`, rangeLabel, ["hint"]),
    ], { cls: ["list-row"] }),
    Stack(`${id}/set/${field}/controls`, [
      press(`${id}/set/${field}/down`, S.LOWER, send(clamp(dial.value - step)), {
        disabled: !active || dial.value <= dial.min,
      }),
      entry(`${id}/set/${field}/value`, dial.value.toFixed(places), (typed) => {
        const wanted = Number(typed);
        return Number.isFinite(wanted) ? send(wanted) : undefined;
      }, { cls: ["num"], disabled: !active, label }),
      press(`${id}/set/${field}/up`, S.RAISE, send(clamp(dial.value + step)), {
        disabled: !active || (max !== undefined && dial.value >= max),
      }),
    ], { align: "center", gap: 4 }),
  ], { dir: "column", gap: 4, cls: ["card"] });
}

function temperatureTone(kelvin: number, targetK: number): Tone {
  if (Math.abs(kelvin - targetK) < 1.0) return "idle";
  return kelvin > targetK ? "on" : "off";
}

function headerReadouts(mode: DockPanelState["mode"], live: Live): ListRow[] {
  const rows: ListRow[] = [];
  const vesselName = reading(live, "dock.vessel");
  const dockedMatter = matterOf(live, "matter.dock");
  rows.push({
    label: S.tfs("module.dock.vessel"),
    value: typeof vesselName === "string" ? vesselName : S.tfs("module.dock.vessel.empty"),
    tone: typeof vesselName === "string" ? "on" : "idle",
  });

  if (mode === "thermostat" || mode === "line_dock") {
    const target = live["thermostat.target_k"];
    if (dockedMatter && target?.kind === "number") {
      rows.push({
        label: S.tfs("module.dock.temperature"),
        value: `${dockedMatter.temperature_k.toFixed(1)} K`,
        tone: temperatureTone(dockedMatter.temperature_k, target.value),
      });
    }
  }

  if (mode === "thermostat" || mode === "line_dock" || mode === "mint") {
    const powered = reading(live, "dock.powered");
    if (typeof powered === "boolean") {
      rows.push({
        label: S.tfs(mode === "line_dock" ? "module.room.supply" : "module.dock.supply"),
        value: S.tfs(
          mode === "line_dock"
            ? (powered ? "module.room.supply.fed" : "module.room.supply.dead")
            : (powered ? "module.dock.supply.fed" : "module.dock.supply.dead"),
        ),
        tone: powered ? "on" : "off",
      });
    }
  }

  if (mode === "line_dock") {
    const lineKpa = reading(live, "line_kpa");
    const limitKpa = reading(live, "line_limit_kpa");
    const full = typeof lineKpa === "number" && typeof limitKpa === "number" && lineKpa >= limitKpa;
    rows.push({
      label: S.tfs("module.line_dock.line"),
      value: typeof lineKpa !== "number"
        ? S.tfs("module.room.line.none")
        : full ? S.tfs("module.room.line.full") : S.tfs("module.room.line.ok"),
      tone: typeof lineKpa !== "number" || full ? "off" : "on",
    });
  }

  return rows;
}

export function dockBody(
  id: string,
  doc: DocumentIdentity,
  state: DockPanelState,
  live: Live | undefined,
  active: boolean,
): UiNode[] {
  if (!live) return [text(`${id}/unavailable`, S.tfs("ui.document.unavailable"), ["notice"])];
  const out: UiNode[] = [LabeledList(`${id}/readouts`, headerReadouts(state.mode, live))];

  if (state.mode === "thermostat" || state.mode === "line_dock") {
    const on = switched(live, "thermostat.on") === true;
    out.push(row(`${id}/toggle/on`, [
      text(`${id}/toggle/on/label`, S.tfs("module.dock.power"), ["grow", "list-label"]),
      press(
        `${id}/toggle/on/switch`,
        S.tfs(on ? "ui.scrubber.on" : "ui.scrubber.off"),
        documentAction(doc, "on", {}),
        { variant: on ? "selected" : "primary", disabled: !active },
      ),
    ], { cls: ["list-row"] }));
    const target = live["thermostat.target_k"];
    if (target?.kind === "number") {
      out.push(dialRow(id, doc, "temperature", S.tfs("module.dock.thermostat"), "K", target, active));
    }
  }

  out.push(row(`${id}/toggle/eject`, [
    text(`${id}/toggle/eject/label`, S.tfs("module.dock.vessel"), ["grow", "list-label"]),
    press(
      `${id}/toggle/eject/switch`,
      S.tfs("module.dock.eject.act"),
      documentAction(doc, "eject", {}),
      { variant: "ghost", disabled: !active },
    ),
  ], { cls: ["list-row"] }));

  if (state.mode === "mint") {
    out.push(row(`${id}/toggle/empty`, [
      text(`${id}/toggle/empty/label`, S.tfs("module.mint.contents"), ["grow", "list-label"]),
      press(
        `${id}/toggle/empty/switch`,
        S.tfs("module.mint.empty.act"),
        documentAction(doc, "empty", {}),
        { variant: "ghost", disabled: !active },
      ),
    ], { cls: ["list-row"] }));
    const amount = live["mint.amount"];
    if (amount?.kind === "number") {
      out.push(dialRow(id, doc, "amount", S.tfs("module.mint.amount"), "mol", amount, active));
    }
    const shelf = shelfEntries(live);
    if (shelf.length) {
      const useInline = shelf.length <= MAX_INLINE_SHELF;
      out.push(Section(`${id}/shelf`, S.tfs("module.mint.dispense.act"), [
        ChoiceGrid(
          `${id}/shelf/grid`,
          shelf.map((item) => {
            const key = `${id}/toggle/dispense/${item.key}`;
            const action = useInline
              ? documentAction(doc, `dispense.${item.key}`, {})
              : scriptAction(doc, "dispense", item.key);
            return Choice(key, {
              label: item.name,
              selected: false,
              event: bind(key, action),
              disabled: !active,
            });
          }),
          {},
        ),
      ]));
    }
  }

  const dockedMatter = matterOf(live, "matter.dock");
  if (dockedMatter) {
    out.push(Section(`${id}/matter/dock`, S.tfs("module.dock.contents"), [
      matterBlock(`${id}/matter/dock/body`, { ...dockedMatter, section: null }),
    ]));
  }
  if (state.mode === "line_dock") {
    const lineMatter = matterOf(live, "matter.port.back");
    if (lineMatter) {
      out.push(Section(`${id}/matter/line`, S.tfs("module.line_dock.line"), [
        matterBlock(`${id}/matter/line/body`, { ...lineMatter, section: null }),
      ]));
    }
  }

  const actions = state.actions ?? [];
  if (actions.length) {
    out.push(Stack(`${id}/act`, actionNodes(id, doc, actions, active), { dir: "column", gap: 4 }));
  }
  out.push(...partsSection(id, live, 0));
  return out;
}
