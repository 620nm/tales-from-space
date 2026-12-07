// Status display panel (content/fixtures/status_display.luau): two 40-char
// message lines and a clear button over sight-replicated entity fields.
import type { UiNode } from "@lunatic/ui";
import { LabeledList, Section } from "@lunatic/ui";
import type { DocumentIdentity, StatusDisplayState } from "../document-model";
import { documentAction, scriptAction } from "../document-action";
import { entry, press, row, text } from "../view";
import * as S from "../strings";

const LINE_MAX = 40;
const capped = (value: string): string => [...value].slice(0, LINE_MAX).join("");

function lineInput(
  id: string,
  doc: DocumentIdentity,
  action: "line1" | "line2",
  label: string,
  button: string,
  initial: string,
  active: boolean,
): UiNode {
  const box = `${id}/act/${action}/value`;
  return row(`${id}/act/${action}`, [
    text(`${id}/act/${action}/label`, label, ["grow", "list-label"]),
    entry(box, initial, () => undefined, { submitOnly: true, disabled: !active, label }),
    press(
      `${id}/act/${action}/send`,
      button,
      (e) => scriptAction(doc, action, capped(e.value ?? "")),
      { submit: box, variant: "primary", disabled: !active, label: button },
    ),
  ], { cls: ["list-row"] });
}

export function statusDisplayBody(
  id: string,
  doc: DocumentIdentity,
  state: StatusDisplayState,
  active: boolean,
): UiNode[] {
  const line1 = state.line1 ?? "";
  const line2 = state.line2 ?? "";
  return [
    Section(`${id}/preview`, S.tfs("ui.status_display.preview"), [
      LabeledList(`${id}/lines`, [
        { label: S.tfs("ui.status_display.top_line"), value: line1 || S.tfs("ui.status_display.blank") },
        { label: S.tfs("ui.status_display.bottom_line"), value: line2 || S.tfs("ui.status_display.blank") },
      ]),
    ]),
    Section(`${id}/controls`, S.tfs("ui.status_display.controls"), [
      lineInput(
        id,
        doc,
        "line1",
        S.tfs("ui.status_display.top_line"),
        S.tfs("ui.status_display.set_top"),
        line1,
        active,
      ),
      lineInput(
        id,
        doc,
        "line2",
        S.tfs("ui.status_display.bottom_line"),
        S.tfs("ui.status_display.set_bottom"),
        line2,
        active,
      ),
      press(
        `${id}/act/clear`,
        S.tfs("ui.status_display.clear"),
        documentAction(doc, "clear", {}),
        { disabled: !active },
      ),
    ]),
  ];
}
