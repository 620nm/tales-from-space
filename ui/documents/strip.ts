// Cross-body equipment strip and dress panel (content/lib/strip.luau).
// Every declared slot keeps its fixed pack order; concealed slots show only
// their label and a covered marker with no button or item identity.
import type { UiNode } from "@lunatic/ui";
import type { DocumentIdentity, StripSlotRow, StripState } from "../document-model";
import { scriptAction } from "../document-action";
import { press, row, text } from "../view";
import * as S from "../strings";

function safeSlot(slot: string, index: number): string {
  return /^[a-zA-Z0-9_.-]+$/.test(slot) && !slot.includes("..") ? slot : `slot-${index}`;
}

function slotControl(
  id: string,
  doc: DocumentIdentity,
  slot: StripSlotRow,
  key: string,
  active: boolean,
): UiNode {
  switch (slot.state) {
    case "covered":
      return text(`${id}/slot/${key}/state`, S.tfs("ui.strip.covered"), ["hint"]);
    case "removing":
      return text(
        `${id}/slot/${key}/state`,
        S.tfs("ui.strip.removing", { item: slot.item ?? "" }),
        ["hint"],
      );
    case "dressing":
      return text(
        `${id}/slot/${key}/state`,
        S.tfs("ui.strip.dressing", { item: slot.item ?? "" }),
        ["hint"],
      );
    case "worn":
      return press(
        `${id}/strip/${key}`,
        slot.item ?? "",
        scriptAction(doc, "strip", slot.slot),
        { disabled: !active || slot.enabled === false },
      );
    case "dress":
      return press(
        `${id}/dress/${key}`,
        S.tfs("ui.strip.put_on", { item: slot.item ?? "" }),
        scriptAction(doc, "dress", slot.slot),
        { disabled: !active || slot.enabled === false },
      );
    case "empty":
    default:
      return text(`${id}/slot/${key}/state`, S.tfs("ui.strip.empty"), ["hint"]);
  }
}

export function stripBody(
  id: string,
  doc: DocumentIdentity,
  state: StripState,
  active: boolean,
): UiNode[] {
  const slots = (Array.isArray(state.slots) ? state.slots : []).slice(0, 32);
  return slots.map((slot, index) => {
    const key = safeSlot(slot.slot ?? "", index);
    return row(
      `${id}/slot/${key}`,
      [
        text(`${id}/slot/${key}/label`, slot.label ?? slot.slot ?? "", ["grow", "list-label"]),
        slotControl(id, doc, slot, key, active),
      ],
      { cls: ["list-row"] },
    );
  });
}
