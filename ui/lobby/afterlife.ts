// The card of somebody whose body is gone: what happened to it, and the ways on
// that the mode offers (content/lib/rounds/afterlife.luau).
import type { Json, UiLabel, UiNode } from "@lunatic/ui";
import { Pane } from "@lunatic/ui";
import type { GameplayView } from "../model";
import type { PanelDocument, ScriptState } from "../document-model";
import { documentAction } from "../document-action";
import { renderLabel } from "../labels";
import { press, row, some, text } from "../view";

type Fields = Record<string, Json>;

function fields(value: unknown): Fields {
  return value && typeof value === "object" && !Array.isArray(value) ? value as Fields : {};
}

function dataOf(doc: PanelDocument): Fields {
  return doc.state?.document === "script" ? fields((doc.state as Partial<ScriptState>).data) : {};
}

export function isAfterlifeDocument(doc: PanelDocument): boolean {
  return dataOf(doc).kind === "afterlife";
}

export function afterlifeOf(
  view: GameplayView,
  panelDocuments?: readonly PanelDocument[],
): PanelDocument | undefined {
  return (panelDocuments ?? Object.values(view.documents ?? {})).find(isAfterlifeDocument);
}

/** Whether this person has asked for the job board, which then stands instead of the card. */
export function atBoard(doc: PanelDocument): boolean {
  return dataOf(doc).phase === "board";
}

function label(value: Json | undefined): string {
  return value ? renderLabel(value as unknown as UiLabel) : "";
}

export function afterlifeCard(doc: PanelDocument): UiNode {
  const data = dataOf(doc);
  const labels = fields(data.labels);
  const offered = new Set((doc.state as Partial<ScriptState>).actions?.map((action) => action.id));
  const way = (id: string, variant?: "primary") => offered.has(id)
    ? press(`afterlife/${id}`, label(labels[id]), documentAction(doc, id, {}), variant ? { variant } : {})
    : null;
  const note = label(data.note);
  // Whoever looks round wants to see the world, not a card in the middle of it.
  const looking = data.phase === "observing";
  return Pane("afterlife", some(
    text("afterlife/title", label(data.title), ["caption"]),
    text("afterlife/cause", label(data.cause), ["mstate"]),
    note ? text("afterlife/note", note, ["hint"]) : null,
    row("afterlife/ways", some(way("respawn", "primary"), way("observe")), { cls: ["afterlife-ways"] }),
  ), {
    cls: ["centered"],
    style: looking ? { position: "absolute", top: 44, left: "42%", width: 260 } : { width: 320 },
  });
}
