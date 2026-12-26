// Pack-owned extensions rendered beside still-native module sections:
// declared pack actions (buttons and bounded text inputs) and the live
// `parts` readout (`content/lib/native_panel.luau`).
import type { ListRow, Tone, UiNode } from "@lunatic/ui";
import { Choice, ChoiceGrid, LabeledList, Section, Stack } from "@lunatic/ui";
import type {
  DocumentIdentity,
  LiveProperty,
  ModuleScriptAction,
  ModuleState,
  PartSlotReading,
} from "../document-model";
import { documentAction, scriptAction } from "../document-action";
import { renderLabel } from "../labels";
import { bind, entry, press, row, text } from "../view";
import * as S from "../strings";

const capped = (value: string, max: number | undefined): string =>
  max === undefined ? value : [...value].slice(0, Math.max(0, max)).join("");

function scriptActions(data: unknown): ModuleScriptAction[] {
  if (!data || typeof data !== "object" || Array.isArray(data)) return [];
  const raw = (data as { actions?: unknown }).actions;
  if (!Array.isArray(raw)) return [];
  return raw.filter((item): item is ModuleScriptAction =>
    !!item && typeof item === "object" && typeof (item as { key?: unknown }).key === "string"
  );
}

function partSlots(live: Record<string, LiveProperty> | undefined): PartSlotReading[] {
  const prop = live?.parts;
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

export function actionNodes(
  id: string,
  doc: DocumentIdentity,
  actions: ModuleScriptAction[],
  active: boolean,
): UiNode[] {
  const bare: ModuleScriptAction[] = [];
  const inputs: ModuleScriptAction[] = [];
  actions.forEach((item) => {
    if (item.input_label != null || (item.max_length && item.max_length > 0)) inputs.push(item);
    else bare.push(item);
  });
  const out: UiNode[] = [];
  if (bare.length) {
    out.push(ChoiceGrid(
      `${id}/act/grid`,
      bare.map((item) => {
        const key = `${id}/act/${item.key}`;
        return Choice(key, {
          label: renderLabel(item.label),
          selected: false,
          event: bind(key, documentAction(doc, item.key, {})),
          disabled: !active,
        });
      }),
      {},
    ));
  }
  for (const item of inputs) {
    const key = `${id}/act/${item.key}`;
    const box = `${key}/value`;
    const rowLabel = renderLabel(item.input_label ?? item.label);
    const submitLabel = renderLabel(item.label) || S.SET;
    out.push(row(key, [
      text(`${key}/label`, rowLabel, ["grow", "list-label"]),
      entry(box, "", () => undefined, { submitOnly: true, disabled: !active, label: rowLabel }),
      press(
        `${key}/send`,
        submitLabel,
        (e) => scriptAction(doc, item.key, capped(e.value ?? "", item.max_length)),
        { submit: box, variant: "primary", disabled: !active, label: submitLabel },
      ),
    ], { cls: ["list-row"] }));
  }
  return out;
}

/** Fitted component sockets section streamed under `live.parts`. */
export function partsSection(
  id: string,
  live: Record<string, LiveProperty> | undefined,
  sectionIndex: number,
): UiNode[] {
  const slots = partSlots(live);
  if (!slots.length) return [];
  const key = `${id}/part/${sectionIndex}`;
  const rows: ListRow[] = slots.map((slot) => {
    const tone: Tone = slot.efficiency > 1 ? "on" : slot.efficiency < 1 ? "off" : "idle";
    return {
      label: slot.name,
      value: S.tfs("module.parts.tier", {
        tier: slot.tier,
        efficiency: slot.efficiency.toFixed(2),
      }),
      tone,
    };
  });
  return [Section(key, S.tfs("module.parts.parts"), [LabeledList(`${key}/readouts`, rows)])];
}

/** Pack action rows and live `parts` readings appended to a module body. */
export function moduleScriptExtras(
  id: string,
  doc: DocumentIdentity,
  script: ModuleState["script"],
  active: boolean,
  sectionIndex: number,
): UiNode[] {
  if (!script) return [];
  const out: UiNode[] = [];
  const actions = scriptActions(script.data);
  if (actions.length) {
    out.push(Stack(`${id}/act`, actionNodes(id, doc, actions, active), { dir: "column", gap: 4 }));
  }
  out.push(...partsSection(id, script.live, sectionIndex));
  return out;
}
