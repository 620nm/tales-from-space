// A ceiling light on a laptop's Controls page (content/lib/light_page.luau):
// its color and brightness to set, and what it draws, from where and with what
// tube.
import type { Json, UiNode } from "@lunatic/ui";
import { ColorField, LabeledList, Notice, Section } from "@lunatic/ui";
import type { DocumentIdentity, LightPageState } from "../document-model";
import { scriptAction } from "../document-action";
import { bind, entry, press, row, text } from "../view";
import * as S from "../strings";
import { formatDialValue, rangeDial } from "./range-dial";

/** Every change is a row in the round's record, so a drag sends few. */
const DRAG_MS = 250;
const MAX_WATT_DECIMALS = 1;

/** The light's view under `light` in a laptop contact's script data. */
export function lightView(data: Json | undefined): LightPageState | undefined {
  if (!data || typeof data !== "object" || Array.isArray(data)) return undefined;
  const view = (data as Record<string, Json>).light;
  return view && typeof view === "object" && !Array.isArray(view)
    ? view as unknown as LightPageState
    : undefined;
}

type LightAct = "light_color" | "light_brightness";

/** A typed value and the press that sends it. */
function typedRow(id: string, doc: DocumentIdentity, act: LightAct, label: string, value: string,
  max: number, active: boolean): UiNode {
  const key = `${id}/act/${act}`;
  const box = `${key}/value`;
  return row(key, [
    text(`${key}/label`, label, ["grow", "list-label"]),
    entry(box, value, () => undefined, { submitOnly: true, disabled: !active, label }),
    press(`${key}/send`, S.SET, (event) => scriptAction(doc, act, (event.value ?? "").trim().slice(0, max)),
      { submit: box, variant: "primary", disabled: !active }),
  ], { cls: ["list-row"] });
}

export function lightBody(id: string, doc: DocumentIdentity, state: LightPageState, active: boolean): UiNode[] {
  const color = S.tfs("ui.light.color");
  const brightness = S.tfs("ui.light.brightness");
  const picker = `${id}/light/color`;
  return [
    ...(state.faulted ? [Notice(`${id}/light/program`, S.tfs("ui.light.program_failed"), { tone: "off" })] : []),
    Section(`${id}/light/state`, S.tfs("ui.light.power"), [LabeledList(`${id}/light/readings`, [
      { label: S.tfs("ui.light.watts"), value: S.tfs("ui.light.watts_value", { watts: formatDialValue(state.watts, MAX_WATT_DECIMALS) }) },
      { label: S.tfs("ui.light.source"), value: S.tfs(`ui.light.source.${state.source}`), tone: state.source === "grid" ? "on" : state.source === "store" ? "idle" : "off" },
      { label: S.tfs("ui.light.tube"), value: S.tfs(`ui.light.tube.${state.socket}`), tone: state.socket === "ok" ? "on" : "off" },
    ])]),
    Section(`${id}/light/look`, color, [
      ColorField(picker, state.color, {
        label: color,
        event: bind(picker, (event) => event.value ? scriptAction(doc, "light_color", event.value) : undefined),
        debounceMs: DRAG_MS,
        disabled: !active,
      }),
      typedRow(id, doc, "light_color", color, state.color, 7, active),
    ]),
    Section(`${id}/light/level`, brightness, [
      rangeDial(`${id}/light/brightness`, {
        label: brightness,
        value: state.brightness,
        min: 0,
        max: 100,
        unit: S.tfs("ui.pipe.unit_pct"),
        bookmarks: [],
        manualInput: false,
        disabled: !active,
        debounceMs: DRAG_MS,
        onCommit: (value) => scriptAction(doc, "light_brightness", String(Math.round(value))),
      }),
      typedRow(id, doc, "light_brightness", brightness, String(state.brightness), 3, active),
    ]),
  ];
}
