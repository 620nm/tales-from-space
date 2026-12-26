// The surgical procedure choice window (content/lib/medical/surgery.luau):
// lists candidate operations when a tool click admits more than one action.
import type { UiNode } from "@lunatic/ui";
import { Section } from "@lunatic/ui";
import type { DocumentIdentity, SurgeryChoice, SurgeryChoicesState } from "../document-model";
import { scriptAction } from "../document-action";
import { column, press, text } from "../view";
import * as S from "../strings";

function choiceLabel(choice: SurgeryChoice): string {
  const opLabel = S.tfs(`surgery.op.${choice.op}`);
  if (choice.organ_name) {
    return S.tfs("module.procedure.on_organ", {
      operation: opLabel,
      organ: choice.organ_name,
    });
  }
  return opLabel;
}

export function surgeryChoicesBody(
  id: string,
  doc: DocumentIdentity,
  state: SurgeryChoicesState,
  active: boolean,
): UiNode[] {
  const choices = Array.isArray(state.choices) ? state.choices : [];
  const heading = state.patient || S.tfs("ui.surgery.choose");
  const buttons = choices.map((choice, index) =>
    press(
      `${id}/choice/${index}`,
      choiceLabel(choice),
      scriptAction(doc, "operate", choice.id),
      { variant: "primary", disabled: !active },
    ),
  );
  return [
    Section(
      `${id}/choices`,
      heading,
      buttons.length
        ? [column(`${id}/choice-list`, buttons, { gap: 4 })]
        : [text(`${id}/choices/empty`, S.tfs("ui.surgery.empty"), ["notice"])],
    ),
  ];
}
