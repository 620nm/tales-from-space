// The one place a gesture id is read. An id is `[<modifiers>_]<button>`
// with the modifiers in the engine's fixed spelling, and its rank is
// `group * 3 + button` (lunatic docs/luau-api/click.md, "Declared item
// gestures"). The rank orders gestures on the client only: the server sorts
// hint rows by group, then each row's declared `order`, then its own
// gesture tie-break, and the card keeps the order it is sent.
import type { UiNode } from "@lunatic/ui";
import { panel, row, text } from "./view";
import * as S from "./strings";

const GROUPS = ["", "shift", "ctrl", "alt", "shift_ctrl", "shift_alt", "ctrl_alt"];
const BUTTONS = ["primary", "secondary", "middle"];
/** Where each button sits on the glyph: the middle one is drawn between
 *  its neighbors, and ranks after them. */
const SQUARE = [0, 2, 1];

export type Gesture = { id: string; keys: string[]; button: number; rank: number };

/** The id as its keys, its button and its rank, or null for a name that
 *  is no pointer slot: `self`, `other`, or a spelling nothing declares. */
export function parse(id: string): Gesture | null {
  const parts = id.split("_");
  const button = BUTTONS.indexOf(parts[parts.length - 1] ?? "");
  if (button < 0) return null;
  const group = GROUPS.indexOf(parts.slice(0, -1).join("_"));
  if (group < 0) return null;
  return {
    id,
    keys: group > 0 ? GROUPS[group]!.split("_") : [],
    button,
    rank: group * 3 + button,
  };
}

/** The gesture a slot press means: the button from the event's kind, the
 *  keys from its flags. Three modifiers at once name no slot. */
export function fromEvent(
  e: { type: string; alt?: boolean; ctrl?: boolean; shift?: boolean },
): Gesture | null {
  const button = e.type === "activate" ? "primary"
    : e.type === "context" ? "secondary"
      : e.type === "middle" ? "middle" : null;
  if (!button) return null;
  const keys = [e.shift ? "shift" : "", e.ctrl ? "ctrl" : "", e.alt ? "alt" : ""];
  return parse([...keys.filter((key) => key !== ""), button].join("_"));
}

/** A client-side fallback order for gestures: the bare click, then the use
 *  key, then the use-on-other-hand key, then every pointer gesture by rank.
 *  It matches the server only among rows of one group and equal `order`,
 *  and even then not for every pointer gesture; rows the server sent keep
 *  the server's order. */
export function order(name: string): number {
  if (name === "primary") return 0;
  if (name === "self") return 1;
  if (name === "other") return 2;
  return 3 + (parse(name)?.rank ?? 0);
}

/** The host binding a key-only gesture is drawn with: `self` is the use
 *  key, `other` the use-on-other-hand key. */
const KEY_BINDINGS: Record<string, string> = { self: "use_self", other: "use_other" };

/** The click that pulls. No pack may declare it, so a row on it with an
 *  implement acts on the thing in tow (the engine's docs/netcode/drag.md). */
export const PULL = "ctrl_primary";

/** Four arrowheads on a cross, by one-pixel rows and columns of an
 *  eighteen-pixel face. */
const DRAG_ARROWS = [
  { left: 8, top: 3, width: 2, height: 12 }, { left: 3, top: 8, width: 12, height: 2 },
  { left: 7, top: 4, width: 4, height: 1 }, { left: 6, top: 5, width: 6, height: 1 },
  { left: 7, top: 13, width: 4, height: 1 }, { left: 6, top: 12, width: 6, height: 1 },
  { left: 4, top: 7, width: 1, height: 4 }, { left: 5, top: 6, width: 1, height: 6 },
  { left: 13, top: 7, width: 1, height: 4 }, { left: 12, top: 6, width: 1, height: 6 },
];

/** The mark after a thing in tow, in the mouse glyph's own frame and light. */
export function dragMark(id: string): UiNode[] {
  return [
    text(`${id}/label`, S.tfs("ui.key.drag"), ["hover-accessible"]),
    panel(id, DRAG_ARROWS.map((style, index) =>
      panel(`${id}/${index}`, [], { cls: ["drag-arrow"], style })), { cls: ["drag-glyph"] }),
  ];
}

/** How many keys a row's rail must fit. The card sizes one rail off the
 *  widest row and gives it to every row, so the left edges stay one edge. */
export function modifierCount(name: string): number {
  return parse(name)?.keys.length ?? 0;
}

/** Compact input glyphs use the same origin as the composed preview above.
 *  `tight` narrows the pills for a card whose widest row holds two keys. */
export function gesture(id: string, name: string, tight = false, bindings?: Record<string, readonly string[]>): UiNode {
  const keyCls = tight ? ["hover-key", "hover-key-tight"] : ["hover-key"];
  const shape = parse(name);
  const children = (shape?.keys ?? [])
    .map((key) => text(`${id}/${key}`, S.tfs(`ui.key.${key}`), keyCls));
  if (!shape) {
    const binding = KEY_BINDINGS[name];
    children.push(...(binding ? bindings?.[binding] ?? [] : [])
      .map((key, index) => text(`${id}/binding/${index}`, key, keyCls)));
  }
  else {
    // All three buttons are drawn and the gesture's own one is lit, so a
    // glance says which part of the mouse the verb is on.
    const lit = SQUARE[shape.button];
    children.push(text(`${id}/mouse-label`, S.tfs(`ui.key.${BUTTONS[shape.button]}`), ["hover-accessible"]));
    children.push(panel(`${id}/mouse`, ["left", "middle", "right"].map((side, index) =>
      panel(`${id}/mouse/${side}`, [], {
        cls: index === lit ? ["mouse-key", "mouse-key-on"] : ["mouse-key"],
        style: { left: 1 + index * 4 },
      })), { cls: ["mouse-glyph"] }));
  }
  return row(id, children, { cls: ["hover-keys"] });
}
