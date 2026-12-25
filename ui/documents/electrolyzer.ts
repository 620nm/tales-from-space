// The electrolyzer's window (`content/lib/process/electrolyzer.luau`): why it
// is or is not splitting water, its load and rate, its two pipes, its switch
// and bay, and the water it can reach.
import type { Json, ListRow, Tone, UiNode } from "@lunatic/ui";
import { LabeledList, Section, Stack } from "@lunatic/ui";
import type {
  DocumentIdentity,
  ElectrolyzerState,
  LiveMatter,
  LiveProperty,
} from "../document-model";
import { OPPOSITE } from "../document-model";
import { documentAction } from "../document-action";
import { kpa, matterBlock, moles } from "../matter-block";
import { press, row, text } from "../view";
import * as S from "../strings";
import { actionNodes } from "./extras";
import { openOutlet } from "./vessel";

type Live = Record<string, LiveProperty>;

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

function heldWater(body: LiveMatter | null): number {
  let held = 0;
  for (const state of body?.states ?? []) {
    if (state.phase !== "liquid" && state.phase !== "solid") continue;
    for (const entry of state.rows ?? []) {
      if (entry.key === "water") held += entry.moles;
    }
  }
  return held;
}

function pipeRow(label: string, pressure: Json | undefined): ListRow {
  return typeof pressure === "number"
    ? { label, value: kpa(pressure), tone: "on" }
    : { label, value: S.tfs("ui.pipe.line_none"), tone: "off" };
}

function outletRow(label: string, pressure: Json | undefined, docked: LiveMatter | null): ListRow {
  return typeof pressure === "number" ? pipeRow(label, pressure) : { label, ...openOutlet(docked) };
}

function statusTone(state: ElectrolyzerState): Tone {
  if (state.status === "working") return "on";
  return state.fault || state.status === "unpowered" ? "off" : "idle";
}

export function electrolyzerBody(
  id: string,
  doc: DocumentIdentity,
  state: ElectrolyzerState,
  live: Live | undefined,
  active: boolean,
): UiNode[] {
  if (!live) return [text(`${id}/unavailable`, S.tfs("ui.document.unavailable"), ["notice"])];
  const on = switched(live, "on");
  const reversed = switched(live, "inverted");
  const powered = reading(live, "powered") === true;
  const vessel = reading(live, "dock.vessel");
  const beaker = matterOf(live, "matter.dock");
  const inlet = matterOf(live, reversed ? "matter.port.front" : "matter.port.back");
  const rows: ListRow[] = [
    {
      label: S.tfs("module.electrolyzer.status"),
      value: S.tfs(`module.electrolyzer.status.${state.status}`),
      tone: statusTone(state),
    },
    {
      label: S.tfs("module.room.supply"),
      value: S.tfs(powered ? "module.room.supply.fed" : "module.room.supply.dead"),
      tone: powered ? "on" : "off",
    },
    {
      label: S.tfs("module.electrolyzer.draw"),
      value: S.tfs("module.electrolyzer.draw.value", { kilowatts: (state.draw_w / 1000).toFixed(1) }),
    },
    {
      label: S.tfs("module.electrolyzer.rate"),
      value: S.tfs("module.electrolyzer.rate.value", { moles: state.water_mol_per_s.toFixed(2) }),
    },
    {
      label: S.tfs("module.electrolyzer.water"),
      value: moles(heldWater(beaker) + heldWater(inlet)),
    },
    pipeRow(
      S.tfs(`module.electrolyzer.inlet.${reversed ? OPPOSITE[state.back] : state.back}`),
      reading(live, reversed ? "out_kpa" : "in_kpa"),
    ),
    outletRow(
      S.tfs(`module.electrolyzer.outlet.${reversed ? state.back : OPPOSITE[state.back]}`),
      reading(live, reversed ? "in_kpa" : "out_kpa"),
      beaker,
    ),
  ];
  const out: UiNode[] = [
    LabeledList(`${id}/readouts`, rows),
    row(`${id}/toggle/on`, [
      text(`${id}/toggle/on/label`, S.tfs("module.dock.power"), ["grow", "list-label"]),
      press(
        `${id}/toggle/on/switch`,
        S.tfs(on ? "ui.scrubber.on" : "ui.scrubber.off"),
        documentAction(doc, "on", {}),
        { variant: on ? "selected" : "primary", disabled: !active },
      ),
    ], { cls: ["list-row"] }),
    row(`${id}/toggle/eject`, [
      text(
        `${id}/toggle/eject/label`,
        typeof vessel === "string" ? vessel : S.tfs("module.electrolyzer.bay.empty"),
        ["grow", "list-label"],
      ),
      press(
        `${id}/toggle/eject/switch`,
        S.tfs("module.dock.eject.act"),
        documentAction(doc, "eject", {}),
        { variant: "default", disabled: !active || typeof vessel !== "string" },
      ),
    ], { cls: ["list-row"] }),
    Stack(`${id}/act`, actionNodes(id, doc, state.actions, active), { dir: "column", gap: 4 }),
  ];
  if (beaker) {
    out.push(Section(`${id}/matter/dock`, S.tfs("module.electrolyzer.beaker"), [
      matterBlock(`${id}/matter/dock/body`, { ...beaker, section: null }),
    ]));
  }
  if (inlet) {
    out.push(Section(`${id}/matter/inlet`, S.tfs("module.electrolyzer.inlet_pipe"), [
      matterBlock(`${id}/matter/inlet/body`, { ...inlet, section: null }),
    ]));
  }
  return out;
}
