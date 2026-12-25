// Node plumbing: the id-to-command table every press is registered in,
// and the thin wrappers the screens build with. Presentation belongs to
// the kit and `theme.ts`; nothing here spells a color or a size.
import type {
  Json,
  StyleProps,
  StyleValue,
  UiEvent,
  UiInlineRun,
  UiNode,
} from "@lunatic/ui";
import {
  Button, Dropdown, Screen,
  type ButtonOpts, type ScreenParts, type ScrollAxis,
} from "@lunatic/ui";
import { MAIN_HUD_SCOPE, act, directShortcuts, type HudScope } from "./hud-scope";

export type Command = Record<string, Json>;
export type Handler = Command | ((event: UiEvent, rawView?: Json) => Command | undefined);
export interface Box {
  cls?: string[];
  style?: StyleProps;
}

const actions = new Map<string, Handler>();
let activeBindScope: HudScope = MAIN_HUD_SCOPE;

export function begin(): void {
  actions.clear();
  activeBindScope = MAIN_HUD_SCOPE;
}

/** Run `fn` with `bind()` automatically wrapping emitted commands in `scope`. */
export function withBindScope<T>(scope: HudScope, fn: () => T): T {
  const previous = activeBindScope;
  activeBindScope = scope;
  try {
    return fn();
  } finally {
    activeBindScope = previous;
  }
}

/** Whether presses being drawn belong to the player's own HUD. */
export const bindsMainHud = (): boolean => activeBindScope === MAIN_HUD_SCOPE;

/** Register what a logical event id means, and answer with that id. */
export function bind(id: string, action: Handler): string {
  actions.set(
    id,
    activeBindScope.inViewport && activeBindScope.camera
      ? act(activeBindScope, action)
      : action,
  );
  return id;
}

export function event(e: UiEvent, rawView?: Json): { action?: Json } {
  const action = actions.get(e.id);
  if (typeof action === "function")
    return { action: action(e, rawView) as Json | undefined };
  return { action };
}

function box(
  type: "panel" | "row" | "column",
  id: string,
  children: UiNode[],
  opts: Box,
): UiNode {
  return {
    id,
    type,
    ...(opts.cls?.length ? { class: opts.cls } : {}),
    ...(opts.style ? { style: opts.style as Record<string, StyleValue> } : {}),
    ...(children.length ? { children } : {}),
  };
}

export const panel = (id: string, children: UiNode[], opts: Box = {}): UiNode =>
  box("panel", id, children, opts);
export const column = (id: string, children: UiNode[], opts: Box = {}): UiNode =>
  box("column", id, children, opts);
export const row = (id: string, children: UiNode[], opts: Box = {}): UiNode =>
  box("row", id, children, opts);

export interface ScreenOpts extends Box {
  /** Which way the body yields: down unless the panes in it scroll down themselves. */
  axis?: ScrollAxis;
  /** As tall as its content rather than the room it is given (`fit`, theme/kit.ts). */
  fit?: boolean;
  /** Another body under the same screen: its scroll starts anew at `<id>/body/<key>`. */
  bodyKey?: string;
}

/** A window's whole body on the kit's `Screen`: bars that never shrink
 *  around the one `Scroll`, at `<id>/body`, which `axis` turns sideways
 *  when the body holds screens of its own (docs/pack-ui/components.md).
 *  Answered as a `panel`, the one type a window descriptor may sit on;
 *  a panel and a column lay out alike (docs/pack-ui/box-model.md). */
export function screen(id: string, parts: ScreenParts, opts: ScreenOpts = {}): UiNode {
  const cls = [...(opts.cls ?? []), ...(opts.fit ? ["fit"] : [])];
  const node: UiNode = {
    ...Screen(id, parts, { ...(cls.length ? { cls } : {}), ...(opts.style ? { style: opts.style } : {}) }),
    type: "panel",
  };
  const across = opts.axis === "x" ? "scroll-x" : opts.axis === "both" ? "scroll-xy" : undefined;
  if (!across && !opts.bodyKey) return node;
  return { ...node, children: node.children?.map((child) => child.id === `${id}/body` ? {
    ...child,
    ...(opts.bodyKey ? { id: `${id}/body/${opts.bodyKey}` } : {}),
    ...(across ? { class: [...(child.class ?? []), across] } : {}),
  } : child) };
}

export function text(
  id: string,
  value: string | number | boolean | null | undefined,
  cls?: string[],
  style?: StyleProps,
  runs?: UiInlineRun[],
): UiNode {
  return {
    id,
    type: "text",
    text: value == null ? "" : String(value),
    ...(cls?.length ? { class: cls } : {}),
    ...(style ? { style: style as Record<string, StyleValue> } : {}),
    ...(runs?.length ? { runs } : {}),
  };
}

/** A press, bound to what it means. The caller's id lands on the button;
 *  every kit option, including its accessible label, stays on that button
 *  when the kit wraps it with an icon. */
export function press(
  id: string,
  caption: string,
  action: Handler,
  opts: Omit<ButtonOpts, "event"> = {},
): UiNode {
  // Keyboard bindings and presses both arrive as activate. Keep their event IDs distinct.
  const eventId = directShortcuts.has(id) ? `button/${id}` : id;
  return Button(id, caption, { ...opts, event: bind(eventId, action) });
}

export interface FieldOpts extends Box {
  label?: string;
  multiline?: boolean;
  flow?: boolean;
  markdown?: boolean;
  placeholder?: string;
  submitOnly?: boolean;
  clearOnSubmit?: boolean;
  blurOnSubmit?: boolean;
  debounceMs?: number;
  revision?: number;
  disabled?: boolean;
  language?: "luau";
}

export function entry(
  id: string,
  value: string,
  callback: (value: string, e: UiEvent) => Command | undefined,
  opts: FieldOpts = {},
): UiNode {
  bind(id, (e) => callback(e.value ?? "", e));
  return {
    id,
    type: opts.multiline ? "textarea" : "input",
    value,
    event: id,
    ...(opts.label ? { label: opts.label } : {}),
    class: [...(opts.flow ? [] : [opts.multiline ? "area" : "entry"]), ...(opts.cls ?? [])],
    ...(opts.style ? { style: opts.style as Record<string, StyleValue> } : {}),
    ...(opts.submitOnly ? { submitOnly: true } : {}),
    ...(opts.flow ? { flow: true } : {}),
    ...(opts.markdown ? { markdown: true } : {}),
    ...(opts.placeholder === undefined ? {} : { placeholder: opts.placeholder }),
    ...(opts.clearOnSubmit ? { clearOnSubmit: true } : {}),
    ...(opts.blurOnSubmit ? { blurOnSubmit: true } : {}),
    ...(opts.debounceMs === undefined ? {} : { debounceMs: opts.debounceMs }),
    ...(opts.disabled ? { disabled: true } : {}),
    ...(opts.revision === undefined ? {} : { revision: opts.revision }),
    ...(opts.language === undefined ? {} : { language: opts.language }),
  };
}

export interface Choice {
  value: string;
  text: string;
}

/** A closed list of choices named by `label`; a change answers with the
 *  chosen value, and a press naming this id in `submitValues` carries it too. */
export function select(
  id: string,
  value: string,
  choices: Choice[],
  callback: (value: string, e: UiEvent) => Command | undefined,
  opts: Box & { label: string; disabled?: boolean },
): UiNode {
  return Dropdown(id, value, choices.map((choice) => ({ value: choice.value, text: choice.text })), {
    label: opts.label,
    event: bind(id, (e) => callback(e.value ?? "", e)),
    ...(opts.cls ? { cls: opts.cls } : {}),
    ...(opts.style ? { style: opts.style } : {}),
    ...(opts.disabled ? { disabled: true } : {}),
  });
}

export function icon(
  id: string,
  sprite: string | null | undefined,
  label = "",
  cls: string[] = [],
): UiNode | null {
  return sprite
    ? { id, type: "image", asset: sprite, text: label, class: ["icon", ...cls] }
    : null;
}

export const inspect = (target: Json): Command => ({
  kind: "examine",
  target,
});

/** Hang a drag token off a press the native inventory validates. */
export const withItem = (node: UiNode, token: string): UiNode => ({
  ...node,
  item: token,
});

/** Nodes a document may spend: the protocol's per-tree budget of 2048
 *  (docs/pack-ui/components.md) less a share for an editor's own rows (~32),
 *  the screen wrappers and slack. One over faults the whole interface. */
export const TREE_ROOM = 2048 - 128;

/** Nodes in a subtree, against the protocol's per-tree budget. */
export const nodeCount = (nodes: UiNode[]): number =>
  nodes.reduce((sum, node) => sum + 1 + nodeCount(node.children ?? []), 0);

export const some = (...nodes: (UiNode | null | false)[]): UiNode[] =>
  nodes.filter((node): node is UiNode => !!node);
