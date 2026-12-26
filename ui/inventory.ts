// Hand, carry and equipment groups share the HUD control row. Individual
// equipment cells retain their anatomical positions and native item claims.
import type { UiEvent, UiNode, WireUnitSpec } from "@lunatic/ui";
import { fmtWireUnit, Pane, Stack } from "@lunatic/ui";
import { hudSlot } from "./slots";
import type { GameplayView, InventoryState, ItemView } from "./model";
import { bodySeatSite, inventoryEventHandler, openStorageSite } from "./inventory-storage";
import { MAIN_HUD_SCOPE, hudCache, act, directShortcuts, id as scopeId, itemId, itemToken, type HudScope } from "./hud-scope";
import { bind, column, panel, press, row, some, text, type Command } from "./view";
import { afterlifeOf } from "./lobby/afterlife";
import * as S from "./strings";

export function inventory(view: GameplayView, scope: HudScope = MAIN_HUD_SCOPE): UiNode | null {
  if (!view.body || !view.state.inventory) return null;
  const current = view.state.inventory;
  return Pane(
    scopeId(scope, "inventory"),
    some(
      Stack(scopeId(scope, "hands"), handSquares(current, scope), { gap: 4 }),
      row(scopeId(scope, "hand-controls"), [
        glyphControl(scopeId(scope, "swap"), { asset: "ui_mark_swap", cls: "hud-mark-swap" }, S.SWAP, act(scope, { kind: "swap" }) as Command),
        glyphControl(scopeId(scope, "drop"), S.MARK_DROP, S.DROP, act(scope, { kind: "drop" }) as Command),
        glyphControl(scopeId(scope, "throw_mode"), S.MARK_THROW,
          view.state.throwing ? S.THROWING : S.THROW, act(scope, { kind: "throw_mode" }) as Command,
          view.state.throwing === true),
      ], { cls: ["hand-actions"] }),
      openers(current, scope),
    ),
    {
      cls: ["hudgroup", "hand-cluster"],
      style: { minWidth: 148, width: 148 },
    },
  );
}

interface AssetMark { asset: string; cls: string }

function isAssetMark(glyph: AssetMark | string): glyph is AssetMark {
  return typeof glyph === "object" && glyph !== null && "asset" in glyph;
}

/** A glyph or drawn mark over its word, with the press stretched across both. */
function glyphControl(id: string, glyph: AssetMark | string, caption: string, action: Command, on = false): UiNode {
  return panel(`${id}/box`, some(
    isAssetMark(glyph)
      ? { id: `${id}/glyph`, type: "image", asset: glyph.asset, class: [glyph.cls] }
      : text(`${id}/glyph`, glyph, ["hud-glyph"]),
    text(`${id}/cap`, caption, ["hud-cap"]),
    // The press is a bare hit box over a glyph and a word, so the word
    // is what it is read out as.
    press(id, "", action, { cls: ["hud-hit"], label: caption }),
  ), { cls: on ? ["hand-action", "hand-action-on"] : ["hand-action"] });
}

export function handSlotHandler(
  index: number, item: ItemView | null | undefined, current: InventoryState,
  scope: HudScope = MAIN_HUD_SCOPE,
): (event: UiEvent) => Command | undefined {
  const presented: InventoryState = { ...current };
  return inventoryEventHandler(
    bodySeatSite(presented, "graspers", index, { Index: 0 }),
    item ? { ...item, contents: presented.held?.[index] ?? item.contents } : item,
    presented,
    () => ({ kind: "hand", index }),
    presented.active === index,
    `hand/${index}`,
    scope,
  );
}

function handSquares(current: InventoryState, scope: HudScope): UiNode[] {
  const hands = current.hands ?? [];
  return hands.map((item, index) => {
    const id = itemId(scope, current.receipt, `hand/${index}/pick`);
    return hudSlot(id, {
      ...(item?.sprite ? { sprite: item.sprite } : {}),
      label: S.hand(index),
      active: current.active === index,
      empty: !item,
      ...(item?.fill ? { fill: item.fill } : {}),
      item: itemToken(scope, current.receipt, `held/${index}`),
      event: bind(id, act(scope, handSlotHandler(index, item, current, scope))),
    }, "hand", "hand-slot");
  });
}

/** The presses that open a held container, floated clear of the cells. */
function openers(current: InventoryState, scope: HudScope): UiNode | null {
  const snapshot = { ...current };
  const rows = (snapshot.hands ?? []).flatMap((_item, index) =>
    snapshot.held?.[index]
      ? [press(itemId(scope, snapshot.receipt, `hand/${index}/open`), S.OPEN,
          act(scope, () => openStorageSite(bodySeatSite(snapshot, "graspers", index, { Index: 0 }), snapshot, `hand/${index}`, scope)),
          { variant: "ghost" })]
      : [],
  );
  return rows.length
    ? Stack(scopeId(scope, "hands-open"), rows, {
        cls: ["hudgroup"], gap: 4,
        style: { minHeight: 28 },
      })
    : null;
}

const wornVisibleByScope = hudCache<boolean>();
const isWornVisible = (scopeKey: string): boolean => wornVisibleByScope.get(scopeKey) ?? true;
// The Eyes-labeled slot shares the top-left cell with ears: tg's
// ui_glasses is the left column's top row (code/__DEFINES/hud.dm:272), and
// no pack roster wears both.
const anatomy: Record<string, [number, number]> = {
  ears: [0, 0], eyewear: [0, 0], headwear: [1, 0], lamp: [1, 0], mask: [2, 0],
  gloves: [0, 1], uniform: [1, 1], suit: [2, 1],
  shoes: [1, 2], id: [2, 2],
};

export function equipmentSlotHandler(
  slotId: string, index: number, worn: InventoryState["equipment"][number] | undefined, current: InventoryState,
  scope: HudScope = MAIN_HUD_SCOPE,
): (event: UiEvent) => Command | undefined {
  const presented: InventoryState = { ...current };
  const site = bodySeatSite(presented, "worn", index, { Index: 0 });
  return inventoryEventHandler(
    site,
    worn?.item ? { ...worn.item, contents: worn.contents } : worn?.item,
    presented,
    (): Command | undefined => {
      if (worn?.contents) return openStorageSite(site, presented, `equipment/${slotId}`, scope);
      return presented.hands?.[presented.active]
        ? { kind: "equip" }
        : { kind: "unequip", slot: slotId };
    },
    false,
    `equipment/${slotId}`,
    scope,
  );
}

export function wornGroup(
  view: GameplayView,
  carry = false,
  scope: HudScope = MAIN_HUD_SCOPE,
): UiNode | null {
  const current = view.state.inventory;
  if (!view.body || !current) return null;
  const roster = view.state.equipment?.slots ?? [];
  if (!roster.length) return null;
  const visible = isWornVisible(scope.scopeKey);
  const squares = roster.flatMap((slot, index) => {
    if ((slot.id === "back" || slot.id === "belt") !== carry) return [];
    if (!carry && !visible) return [];
    const worn = (current.equipment ?? []).find((row) => row.slot === index);
    const id = itemId(scope, current.receipt, `equipment/${slot.id}/pick`);
    const square = hudSlot(id, {
      ...(worn?.item?.sprite ? { sprite: worn.item.sprite } : {}),
      label: S.short(slot.label),
      empty: !worn?.item,
      ...(worn?.item?.fill ? { fill: worn.item.fill } : {}),
      item: itemToken(scope, current.receipt, `equipment/${slot.id}`),
      event: bind(id, act(scope, equipmentSlotHandler(slot.id, index, worn, current, scope))),
    }, slot.id);
    const position = anatomy[slot.id] ?? [index % 3, Math.floor(index / 3) + 3];
    return [{ ...square, ...(!carry ? { style: { position: "absolute" as const, left: position[0] * 44, top: position[1] * 44 } } : {}) }];
  });
  if (carry) return Stack(scopeId(scope, "carry"), squares, {
    dir: "column", gap: 4, cls: ["hudgroup"], style: { width: 40, minWidth: 40 },
  });
  return column(
    scopeId(scope, "worn-group"),
    [...squares, wornToggle(scope, visible)],
    { cls: ["hudgroup"], style: { position: "relative", width: 128, minWidth: 128, height: 128 } },
  );
}

/** The one square in the grid that never moves and never holds an item. */
function wornToggle(scope: HudScope, visible: boolean): UiNode {
  const toggleId = scopeId(scope, "worn-toggle");
  return panel(`${toggleId}/box`, some(
    { id: `${toggleId}/glyph`, type: "image", asset: "ui_mark_worn", class: ["worn-mark"] },
    text(`${toggleId}/cap`, S.WORN, ["worn-cap"]),
    press(toggleId, "", () => { wornVisibleByScope.set(scope.scopeKey, !visible); return undefined; }, {
      // The lit edge belongs to the box, which wears `worn-on`; the press
      // is the square over it and draws nothing.
      cls: ["hud-hit"],
      label: S.WORN,
    }),
  ), {
    cls: visible ? ["worn-toggle", "worn-on"] : ["worn-toggle"],
    style: { position: "absolute", left: 0, bottom: 0 },
  });
}

interface Reading { key: string; label: string; value: string }

function formatVital(
  value: number | undefined,
  slot: { suffix?: string; unit?: WireUnitSpec | null },
): string {
  if (typeof value !== "number" || !Number.isFinite(value)) return S.NO_READING;
  if (slot.unit) return fmtWireUnit(value, slot.unit);
  return `${Math.round(value)}${slot.suffix ?? ""}`;
}

/** The readouts this body is sending, in the roster's own words. */
function readings(view: GameplayView, scope: HudScope): Reading[] {
  const samples = view.state.vitals?.values ?? [];
  const roster = view.state.readouts?.slots ?? [];
  return samples.flatMap((sample, index) => {
    const slot = roster[sample.slot] ?? roster[index];
    if (!slot) return [];
    return [{
      key: scopeId(scope, `vital/${index}`),
      label: slot.label,
      value: formatVital(sample.value, slot),
    }];
  });
}

/** The body's own readouts sit beside the target figure. */
export function targetMeta(view: GameplayView, scope: HudScope = MAIN_HUD_SCOPE): UiNode | null {
  if (!view.body || afterlifeOf(view)) return null;
  const lines = readings(view, scope);
  return Stack(scopeId(scope, "target-meta"), some(
    lines.length
      ? column(scopeId(scope, "target-status"), lines.map((line, index) => Stack(line.key, some(
          index === 0 ? text(scopeId(scope, "target-status/dot"), S.MARK_STATUS, ["status-dot"]) : null,
          text(`${line.key}/key`, line.label, ["status-key"]),
          text(`${line.key}/value`, line.value),
        ), { gap: 4, align: "center" })), { cls: ["target-status"] })
      : null,
  ), { dir: "column", gap: 7, align: "center", cls: ["hudgroup"] });
}

export function shortcut(id: string, view: GameplayView): Command | undefined {
  if (id.startsWith("target."))
    return { kind: "target_slot", slot: Number(id.slice(7)) };
  if (id === "quick_store") {
    const slot = view.state.equipment?.slots?.find((row) => row.quick_store);
    return slot ? { kind: "store", dest: { Equipment: slot.id } } : undefined;
  }
  return directShortcuts.has(id) ? { kind: id } : undefined;
}
