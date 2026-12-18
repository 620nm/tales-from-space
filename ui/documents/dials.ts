// Pack-owned dial window (content/lib/dial_panel.luau) for carried tools such
// as the RPD and decal painter. Each dial's live selection arrives under
// `live["dial." + dial.key]` as a 0-based index string; pressing the caption
// steps to the next position and pressing a tile writes that position directly.
import type { UiNode } from "@lunatic/ui";
import { Choice, ChoiceGrid, Stack } from "@lunatic/ui";
import type { DialsState, DialSpecView, DocumentIdentity, LiveProperty } from "../document-model";
import { documentAction, scriptAction } from "../document-action";
import { bind, press, row, text } from "../view";
import * as S from "../strings";

type Live = Record<string, LiveProperty>;

function dialOptions(
  id: string,
  doc: DocumentIdentity,
  dial: DialSpecView,
  selected: string,
  active: boolean,
): UiNode[] {
  const out: UiNode[] = [];
  let open: { group: string; choices: UiNode[] } | null = null;
  for (const option of dial.options) {
    const group = option.group ?? "";
    const key = `${id}/dial/${dial.key}/${option.value}`;
    if (!open || open.group !== group) {
      if (group) out.push(text(`${key}/group`, group, ["section-title"]));
      open = { group, choices: [] };
      out.push(ChoiceGrid(`${key}/grid`, open.choices, {}));
    }
    open.choices.push(Choice(key, {
      label: option.label,
      ...(option.icon ? { sprite: option.icon } : {}),
      ...(option.color ? { color: option.color } : {}),
      selected: option.value === selected,
      event: bind(
        key,
        dial.direct
          ? documentAction(doc, `set_${dial.key}_${option.value}`, {})
          : scriptAction(doc, `set_${dial.key}`, option.value),
      ),
      disabled: !active,
    }));
  }
  return out;
}

export function dialsBody(
  id: string,
  doc: DocumentIdentity,
  state: DialsState,
  live: Live | undefined,
  active: boolean,
): UiNode[] {
  if (!live) return [text(`${id}/unavailable`, S.tfs("ui.document.unavailable"), ["notice"])];
  return (state.dials ?? []).map((dial) => {
    const prop = live[`dial.${dial.key}`];
    const selected = prop?.kind === "choice" ? prop.value : "";
    const current = dial.options.find((option) => option.value === selected)?.label ?? "";
    const head = row(`${id}/dial/${dial.key}/head`, [
      text(`${id}/dial/${dial.key}/label`, dial.label, ["grow", "list-label"]),
      press(
        `${id}/dial/${dial.key}/cycle`,
        current,
        documentAction(doc, `cycle_${dial.key}`, {}),
        { disabled: !active, label: current, cls: ["mod-pill"] },
      ),
    ], { cls: ["module-row"] });
    return Stack(`${id}/dial/${dial.key}`, [
      head,
      ...dialOptions(id, doc, dial, selected, active),
    ], { dir: "column", gap: 4 });
  });
}
