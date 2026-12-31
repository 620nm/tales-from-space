// Shared tiling configuration panel (content/lib/tiling_menu.luau) rendered for
// both the Rapid Tiling Device (`rtd`) and in-hand floor tiles (`floor_tile`).
// Mirrors the map editor's Variations layout: Set, Kinds (above Paints) with live
// active-set sprites, Paints with color swatches, a 9-cardinal Compass showing
// only valid slots per Kind with Numpad tooltips, and Subfloor Layer modes.
import type { CompassCells, CompassSlot, UiNode } from "@lunatic/ui";
import { Choice, ChoiceGrid, Compass, Gauge, Stack } from "@lunatic/ui";
import type {
  BuildRecipe,
  DocumentIdentity,
  LiveProperty,
  PanelDocument,
  TilingState,
} from "../document-model";
import type { GameplayView } from "../model";
import { documentAction } from "../document-action";
import { buildBody } from "./build";
import { bind, column, press, row, some, text, type Command } from "../view";

type Live = Record<string, LiveProperty>;

const COMPASS_SLOTS: readonly CompassSlot[] = [
  "nw", "n", "ne",
  "w", "center", "e",
  "sw", "s", "se",
];

const NUMPAD_DIGIT: Readonly<Record<CompassSlot, string>> = {
  nw: "7", n: "8", ne: "9",
  w: "4", center: "5", e: "6",
  sw: "1", s: "2", se: "3",
};

const TARGET_SLOT_TO_COMPASS: Readonly<Record<string, CompassSlot>> = {
  "target.7": "nw",
  "target.8": "n",
  "target.9": "ne",
  "target.4": "w",
  "target.5": "center",
  "target.6": "e",
  "target.1": "sw",
  "target.2": "s",
  "target.3": "se",
  "tiling.center": "center",
};

const MODE_OPTIONS = [
  { value: "0", label: "Build" },
  { value: "1", label: "Deconstruct" },
  { value: "2", label: "Copy" },
];

function liveIndex(live: Live | undefined, key: string, fallback: string): string {
  const prop = live?.[`dial.${key}`];
  return prop?.kind === "choice" ? prop.value : fallback;
}

export function tilingBody(
  id: string,
  doc: DocumentIdentity,
  state: TilingState,
  live: Live | undefined,
  active: boolean,
): UiNode[] {
  const sections: UiNode[] = [];
  const sets = state.sets ?? [];
  const kinds = state.kinds ?? [];
  const paints = state.paints ?? [];
  const slots = state.slots ?? [];
  const layers = state.layers ?? [];

  const selectedSet = liveIndex(live, "set", "0");
  const selectedKind = liveIndex(live, "kind", "0");
  const selectedPaint = liveIndex(live, "paint", "0");
  const selectedDir = liveIndex(live, "dir", "4");
  const selectedLayer = liveIndex(live, "layer", "0");

  const activeSetId = sets.find((entry) => entry.value === selectedSet)?.id ?? sets[0]?.id ?? "tiled";
  const activeKindId = kinds.find((entry) => entry.value === selectedKind)?.id ?? kinds[0]?.id ?? "grid";
  const validList = state.valid_dirs?.[activeKindId] ?? ["center"];
  const validSet = new Set<string>(validList);

  if (state.mode === "rtd" && state.rtd) {
    const selectedMode = liveIndex(live, "mode", "0");
    const maxMatter = state.rtd.max_matter > 0 ? state.rtd.max_matter : 350;
    const copied = state.rtd.copied_decals ?? 0;
    sections.push(Stack(`${id}/rtd`, [
      row(`${id}/rtd/matter-row`, [
        text(`${id}/rtd/matter-label`, "Matter", ["list-label"]),
        Gauge(`${id}/rtd/matter-bar`, Math.max(0, Math.min(1, state.rtd.matter / maxMatter))),
        text(`${id}/rtd/matter-num`, `${state.rtd.matter} / ${maxMatter}`, ["stock"]),
      ], { cls: ["module-row"] }),
      ChoiceGrid(`${id}/rtd/modes`, MODE_OPTIONS.map((opt) => {
        const key = `${id}/mode/${opt.value}`;
        return Choice(key, {
          label: opt.label,
          selected: selectedMode === opt.value,
          event: bind(key, documentAction(doc, `set_mode_${opt.value}`, {})),
          disabled: !active,
        });
      }), {}),
      ...(copied > 0 ? [
        row(`${id}/rtd/decals`, [
          text(`${id}/rtd/decals-count`, `${copied} copied decal(s)`, ["grow", "hint"]),
          press(
            `${id}/rtd/decals-clear`,
            "Clear",
            documentAction(doc, "clear_decals", {}),
            { disabled: !active, cls: ["mod-pill"] },
          ),
        ], { cls: ["module-row"] }),
      ] : []),
    ], { dir: "column", gap: 4 }));
  }

  // Set (hidden when a tool owns only one set, e.g. catwalk_tile)
  if (sets.length > 1) {
    sections.push(Stack(`${id}/set`, [
      text(`${id}/set/label`, "Set", ["section-title"]),
      ChoiceGrid(`${id}/set/grid`, sets.map((entry) => {
        const key = `${id}/set/${entry.value}`;
        return Choice(key, {
          label: entry.label,
          selected: selectedSet === entry.value,
          event: bind(key, documentAction(doc, `set_set_${entry.value}`, {})),
          disabled: !active,
        });
      }), {}),
    ], { dir: "column", gap: 4 }));
  }

  // Kinds (above Paints, matching editor Variations flyout)
  sections.push(Stack(`${id}/kinds`, [
    text(`${id}/kinds/label`, "Kinds", ["section-title"]),
    ChoiceGrid(`${id}/kinds/grid`, kinds.map((entry) => {
      const key = `${id}/kind/${entry.value}`;
      const sprite = entry.previews?.[activeSetId];
      return Choice(key, {
        label: entry.label,
        ...(sprite ? { sprite } : {}),
        selected: selectedKind === entry.value,
        event: bind(key, documentAction(doc, `set_kind_${entry.value}`, {})),
        disabled: !active,
      });
    }), {}),
  ], { dir: "column", gap: 4 }));

  // Paints
  sections.push(Stack(`${id}/paints`, [
    row(`${id}/paints/head`, [
      text(`${id}/paints/label`, "Paints", ["grow", "section-title"]),
      press(
        `${id}/paints/cycle`,
        "Shift+C",
        documentAction(doc, "cycle_paint", {}),
        { disabled: !active, label: "Cycle paint (Shift+C)", cls: ["mod-pill"] },
      ),
    ], { cls: ["module-row"] }),
    ChoiceGrid(`${id}/paints/grid`, paints.map((entry) => {
      const key = `${id}/paint/${entry.value}`;
      return Choice(key, {
        label: entry.label,
        color: entry.swatch,
        selected: selectedPaint === entry.value,
        event: bind(key, documentAction(doc, `set_paint_${entry.value}`, {})),
        disabled: !active,
      });
    }), {}),
  ], { dir: "column", gap: 4 }));

  // 9-cardinal Direction compass (hidden when no directional variants exist)
  if (slots.length > 0) {
    const cells: CompassCells = {};
    for (const entry of slots) {
      if (!validSet.has(entry.slot)) continue;
      const key = `${id}/dir/${entry.value}`;
      const digit = NUMPAD_DIGIT[entry.slot];
      cells[entry.slot] = {
        id: key,
        text: entry.short_label,
        label: entry.label,
        tooltip: `${entry.label} (Numpad ${digit})`,
        selected: selectedDir === entry.value,
        event: bind(key, documentAction(doc, `set_dir_${entry.value}`, {})),
      };
    }
    const canTurn = validSet.size > 1;
    sections.push(Stack(`${id}/dir`, [
      row(`${id}/dir/head`, [
        text(`${id}/dir/label`, "Direction", ["grow", "section-title"]),
        press(
          `${id}/dir/ccw`,
          "↺",
          documentAction(doc, "rotate_ccw", {}),
          { disabled: !active || !canTurn, label: "Rotate CCW (Shift+R)", cls: ["mod-pill"] },
        ),
        press(
          `${id}/dir/cw`,
          "↻",
          documentAction(doc, "rotate_cw", {}),
          { disabled: !active || !canTurn, label: "Rotate CW (R)", cls: ["mod-pill"] },
        ),
      ], { cls: ["module-row"] }),
      Compass(`${id}/dir/compass`, cells, { disabled: !active }),
    ], { dir: "column", gap: 4 }));
  }

  // Subfloor layer modes (hidden when no layer modes are declared)
  if (layers.length > 0) {
    sections.push(Stack(`${id}/layer`, [
      text(`${id}/layer/label`, "Layer", ["section-title"]),
      ChoiceGrid(`${id}/layer/grid`, layers.map((entry) => {
        const key = `${id}/layer/${entry.value}`;
        return Choice(key, {
          label: entry.label,
          selected: selectedLayer === entry.value,
          event: bind(key, documentAction(doc, `set_layer_${entry.value}`, {})),
          disabled: !active,
        });
      }), {}),
    ], { dir: "column", gap: 4 }));
  }

  // Optional deck construction recipes (shared by floor_tile)
  if (state.recipes && state.recipes.length > 0) {
    sections.push(column(`${id}/deck-construction`, some(
      text(`${id}/deck-construction/label`, "Deck Construction", ["section-title"]),
      ...buildBody(id, doc, {
        kind: "build",
        ...(state.material ? { material: state.material } : {}),
        ...(state.armed ? { armed: state.armed } : {}),
        recipes: state.recipes as BuildRecipe[],
      }, active),
    )));
  }

  return sections;
}

export interface TilingShortcutResult {
  handled: boolean;
  action?: Command;
}

/** Intercept tiling hotkeys (Numpad 0..9, R, Shift+R, Shift+C) while an active
 *  `kind === "tiling"` document is open; otherwise return `{ handled: false }`. */
export function tilingShortcut(
  bindingId: string,
  _view: GameplayView,
  panelDocuments: readonly PanelDocument[],
): TilingShortcutResult {
  const isDir = bindingId in TARGET_SLOT_TO_COMPASS;
  const isRotateCw = bindingId === "throw_mode";
  const isRotateCcw = bindingId === "tiling.rotate_ccw";
  const isCyclePaint = bindingId === "tiling.cycle_paint";
  if (!isDir && !isRotateCw && !isRotateCcw && !isCyclePaint) {
    return { handled: false };
  }
  const open = panelDocuments.find((doc) => {
    const state = doc.state as { document?: string; status?: number; data?: { kind?: string } } | undefined;
    const active = state?.status === undefined || state.status >= 2;
    return active && state?.document === "script" && state.data?.kind === "tiling";
  });
  if (!open) return { handled: false };

  const state = (open.state as { data?: TilingState; live?: Live } | undefined);
  const data = state?.data;
  if (!data) return { handled: false };

  if (isCyclePaint) {
    return { handled: true, action: documentAction(open, "cycle_paint", {}) };
  }
  if ((data.slots?.length ?? 0) === 0) {
    return { handled: false };
  }
  if (isRotateCw) {
    return { handled: true, action: documentAction(open, "rotate_cw", {}) };
  }
  if (isRotateCcw) {
    return { handled: true, action: documentAction(open, "rotate_ccw", {}) };
  }
  const slot = TARGET_SLOT_TO_COMPASS[bindingId]!;
  const kindValue = liveIndex(state?.live, "kind", "0");
  const kindId = data.kinds.find((k) => k.value === kindValue)?.id ?? data.kinds[0]?.id ?? "grid";
  const validDirs = data.valid_dirs?.[kindId] ?? [];
  if (!validDirs.includes(slot)) {
    return { handled: true };
  }
  const slotIndex = COMPASS_SLOTS.indexOf(slot);
  return { handled: true, action: documentAction(open, `set_dir_${slotIndex}`, {}) };
}
