import type { Json, UiLabel, UiNode } from "@lunatic/ui";
import type { GameplayView } from "./model";
import type { PanelDocument, ScriptState } from "./document-model";
import { renderLabel } from "./labels";
import { isAfterlifeDocument } from "./lobby/afterlife";
import { documentAction } from "./document-action";
import { act, id as scopeId, type HudScope } from "./hud-scope";
import { column, panel, press, row, some, text } from "./view";
import * as S from "./strings";
import { gearPower, gearSurface, type GearPowerPiece } from "./documents/gear-power";

interface Action { id: string; label: UiLabel; sprite?: string; state?: string; pinned?: boolean }
interface Group { id: string; label: UiLabel; actions: Action[] }
interface Surface { presentation?: string; groups?: Group[] }

export function actionSurface(doc: PanelDocument): Surface | undefined {
  const state = doc.state;
  if (state?.document !== "script") return undefined;
  const data = (state as Partial<ScriptState>).data;
  if (!data || typeof data !== "object" || Array.isArray(data)) return undefined;
  if (data.presentation !== "actions" && data.presentation !== "intent") return undefined;
  return data as unknown as Surface;
}

/** Each HUD collects worn gear and item-owned actions from its own documents. */
export function hudControls(
  view: GameplayView,
  scope: HudScope,
  panelDocuments?: readonly PanelDocument[],
): { nodes: UiNode[]; afterlife: boolean } {
  let afterlife = false;
  const pieces: GearPowerPiece[] = [];
  const groups = new Map<string, { label: UiLabel; buttons: UiNode[]; intent: boolean }>();
  for (const doc of panelDocuments ?? Object.values(view.documents ?? {})) {
    if (view.body && !afterlife) afterlife = isAfterlifeDocument(doc);
    const data = actionSurface(doc);
    if (!data) {
      const gear = gearSurface(doc)?.gear;
      if (gear) pieces.push({ doc, gear });
      continue;
    }
    for (const group of data.groups ?? []) {
      let merged = groups.get(group.id);
      if (!merged) { merged = { label: group.label, buttons: [], intent: data.presentation === "intent" }; groups.set(group.id, merged); }
      for (const action of group.actions ?? []) {
        const id = scopeId(scope, `action/${doc.id}/${doc.generation}/${action.id}`);
        const label = renderLabel(action.label);
        const button = press(id, label, act(scope, documentAction(doc, action.id, {})), {
          variant: action.state === "on" ? "selected" : "default",
          disabled: doc.state?.status !== undefined && doc.state.status < 2,
          label,
          cls: ["action-button"],
        });
        merged.buttons.push(scope.inViewport ? button : {
          ...button,
          actionKey: `${group.id}/${action.id}`,
          actionDocument: doc.id, actionGeneration: doc.generation,
        });
      }
    }
  }
  const actions: UiNode[] = [];
  const intents: UiNode[] = [];
  for (const [key, group] of groups)
    (group.intent ? intents : actions).push(
      strip(scopeId(scope, `actions/${key}`), key, renderLabel(group.label), group.buttons, scope),
    );
  // The controls that belong to no document: what the held item does.
  if (view.body && view.state.inventory) actions.unshift(strip(scopeId(scope, "item-actions"), "item-controls", S.ITEMS, [
    press(scopeId(scope, "use_other"), S.USE_OTHER, act(scope, { kind: "use_other" }), { cls: ["action-button"] }),
    press(scopeId(scope, "use_self"), S.USE, act(scope, { kind: "use_self" }), { cls: ["action-button"] }),
    press(scopeId(scope, "equip"), S.EQUIP, act(scope, { kind: "equip" }), { cls: ["action-button"] }),
  ], scope));
  if (view.body && view.state.bodyStatus?.state.controllable) actions.push(strip(
    scopeId(scope, "body-actions"), "body-controls", S.tfs("ui.body.posture"), [
      press(scopeId(scope, "rest"), S.tfs("ui.body.rest"), act(scope, { kind: "set_resting", on: true }), { cls: ["action-button"] }),
      press(scopeId(scope, "stand"), S.tfs("ui.body.stand"), act(scope, { kind: "set_resting", on: false }), { cls: ["action-button"] }),
    ], scope,
  ));
  const nodes = some(
    gearPower(pieces, scope),
    actions.length
      ? panel(scopeId(scope, "action-anchor"), [row(scopeId(scope, "action-strip"), actions, { cls: ["hudgroup", "action-strip"] })],
        { cls: ["hudgroup"], style: { width: "100%" } })
      : null,
    intents.length ? row(scopeId(scope, "intent"), intents, { cls: ["hudgroup", "action-strip"] }) : null,
  );
  return { nodes, afterlife };
}

/** One group in the strip: its word above it, its presses in a host row. */
function strip(id: string, key: string, label: string, buttons: UiNode[], scope: HudScope): UiNode {
  const buttonBox = panel(`${id}/buttons`, buttons, { cls: ["action-buttons"] });
  return column(id, [
    text(`${id}/title`, label, ["group-label"]),
    scope.inViewport ? buttonBox : { ...buttonBox, actionGroup: key },
  ], { cls: ["hudgroup", "action-group"] });
}
