// Dock machine panels (`content/lib/dock_panel.luau`): plain vessel docks,
// thermostat docks, pipe-backed line docks, flow docks that heat their own
// contents between two pipes, and substance dispensers.
import type { Json, ListRow, SliderScale, Tone, UiNode } from "@lunatic/ui";
import { Choice, ChoiceGrid, LabeledList, Section, Stack } from "@lunatic/ui";
import type {
  DockDialState,
  DockPanelState,
  DockShelfEntry,
  DocumentIdentity,
  LiveMatter,
  LiveProperty,
} from "../document-model";
import { documentAction, scriptAction } from "../document-action";
import { matterBlock } from "../matter-block";
import { bind, press, row, text } from "../view";
import * as S from "../strings";
import { actionNodes, partsSection } from "./extras";
import { formatDialValue, rangeDial } from "./range-dial";

type Live = Record<string, LiveProperty>;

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

function shelfEntries(state: DockPanelState): DockShelfEntry[] {
  return Array.isArray(state.shelf) ? state.shelf : [];
}

function dialRow(
  id: string,
  doc: DocumentIdentity,
  field: string,
  label: string,
  unit: string,
  dial: DockDialState,
  active: boolean,
  scale: SliderScale = "linear",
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

function temperatureTone(kelvin: number, targetK: number): Tone {
  if (Math.abs(kelvin - targetK) < 1.0) return "idle";
  return kelvin > targetK ? "on" : "off";
}

const hasThermostat = (mode: DockPanelState["mode"]): boolean =>
  mode === "thermostat" || mode === "line_dock" || mode === "flow_dock";

function portRow(label: string, kpa: Json | undefined): ListRow {
  const joined = typeof kpa === "number";
  return {
    label,
    value: joined ? `${kpa.toFixed(1)} kPa` : S.tfs("module.room.line.none"),
    tone: joined ? "on" : "off",
  };
}

function statusTone(status: string): Tone {
  if (status === "working") return "on";
  return status === "standby" || status === "bay" ? "idle" : "off";
}

function headerReadouts(state: DockPanelState, live: Live): ListRow[] {
  const mode = state.mode;
  const rows: ListRow[] = [];
  const vesselName = reading(live, "dock.vessel");
  const heated = matterOf(live, mode === "flow_dock" ? "matter.holder" : "matter.dock");
  if (mode === "flow_dock" && state.status) {
    rows.push({
      label: S.tfs("module.flow_dock.status"),
      value: S.tfs(`module.flow_dock.status.${state.status}`),
      tone: statusTone(state.status),
    });
  }
  rows.push({
    label: S.tfs("module.dock.vessel"),
    value: typeof vesselName === "string" ? vesselName : S.tfs("module.dock.vessel.empty"),
    tone: typeof vesselName === "string" ? "on" : "idle",
  });

  if (hasThermostat(mode)) {
    const target = state.target_k;
    // A jar with nothing in it has no temperature worth reading.
    if (heated && (mode !== "flow_dock" || heated.states.length > 0) && target && typeof target.value === "number") {
      rows.push({
        label: S.tfs("module.dock.temperature"),
        value: `${heated.temperature_k.toFixed(1)} K`,
        tone: temperatureTone(heated.temperature_k, target.value),
      });
    }
  }

  if (hasThermostat(mode) || mode === "mint") {
    const piped = mode === "line_dock" || mode === "flow_dock";
    const powered = reading(live, "dock.powered");
    if (typeof powered === "boolean") {
      rows.push({
        label: S.tfs(piped ? "module.room.supply" : "module.dock.supply"),
        value: S.tfs(
          piped
            ? (powered ? "module.room.supply.fed" : "module.room.supply.dead")
            : (powered ? "module.dock.supply.fed" : "module.dock.supply.dead"),
        ),
        tone: powered ? "on" : "off",
      });
    }
  }

  if (mode === "flow_dock") {
    // It always faces east: `in` is its west mouth, whichever way it flows.
    const east = switched(live, "inverted") === true;
    rows.push(portRow(
      S.tfs(east ? "module.flow_dock.inlet.east" : "module.flow_dock.inlet.west"),
      reading(live, east ? "out_kpa" : "in_kpa"),
    ));
    rows.push(portRow(
      S.tfs(east ? "module.flow_dock.outlet.west" : "module.flow_dock.outlet.east"),
      reading(live, east ? "in_kpa" : "out_kpa"),
    ));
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
  const out: UiNode[] = [LabeledList(`${id}/readouts`, headerReadouts(state, live))];

  if (hasThermostat(state.mode)) {
    const on = switched(live, "on") ?? state.on === true;
    out.push(row(`${id}/toggle/on`, [
      text(`${id}/toggle/on/label`, S.tfs("module.dock.power"), ["grow", "list-label"]),
      press(
        `${id}/toggle/on/switch`,
        S.tfs(on ? "ui.scrubber.on" : "ui.scrubber.off"),
        documentAction(doc, "on", {}),
        { variant: on ? "selected" : "primary", disabled: !active },
      ),
    ], { cls: ["list-row"] }));
    const target = state.target_k;
    if (target) {
      out.push(dialRow(id, doc, "temperature", S.tfs("module.dock.thermostat"), "K", target, active, "linear"));
    }
  }

  out.push(row(`${id}/toggle/eject`, [
    text(`${id}/toggle/eject/label`, S.tfs("module.dock.vessel"), ["grow", "list-label"]),
    press(
      `${id}/toggle/eject/switch`,
      S.tfs("module.dock.eject.act"),
      documentAction(doc, "eject", {}),
      { variant: "default", disabled: !active },
    ),
  ], { cls: ["list-row"] }));

  if (state.mode === "mint") {
    out.push(row(`${id}/toggle/empty`, [
      text(`${id}/toggle/empty/label`, S.tfs("module.mint.contents"), ["grow", "list-label"]),
      press(
        `${id}/toggle/empty/switch`,
        S.tfs("module.mint.empty.act"),
        documentAction(doc, "empty", {}),
        { variant: "default", disabled: !active },
      ),
    ], { cls: ["list-row"] }));
    const amount = state.amount;
    if (amount) {
      out.push(dialRow(id, doc, "amount", S.tfs("module.mint.amount"), "mol", amount, active));
    }
    const shelf = shelfEntries(state);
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

  if (state.mode === "flow_dock") {
    const jar = matterOf(live, "matter.holder");
    if (jar) {
      out.push(Section(`${id}/matter/jar`, S.tfs("module.flow_dock.contents"), [
        matterBlock(`${id}/matter/jar/body`, { ...jar, section: null }),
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
