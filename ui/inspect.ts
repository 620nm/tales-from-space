// Looking at things: the receipt toasts down the left edge and the
// window holding the whole record, whose runs wear the colors the
// server wrote them in. The hover card and the menu over a tile are the
// overlay package's, in `overlay/main.tsx`.
import type { UiNode } from "@lunatic/ui";
import { color, Pane, Stack, t } from "@lunatic/ui";
import type { MatterBlock, MatterRow } from "./document-model";
import type { GameplayView } from "./model";
import { kelvin, kpa, liters, mass, matterBlock } from "./matter-block";
import { MAIN_HUD_SCOPE, hudCache, id as scopeId, type HudScope } from "./hud-scope";
import { column, icon, panel, press, row, screen, some, text } from "./view";
import * as S from "./strings";

type Inspection = NonNullable<GameplayView["state"]["inspections"]>[number];
interface InspectLocalState {
  historyOpen: boolean;
  pins: Set<number>;
  dismissed: Set<number>;
  opened: Set<number>;
  identity: number | null | undefined;
  toastSequences: number[];
  lastSequence: number;
}
const inspectStates = hudCache<InspectLocalState>();

function inspectState(scopeKey: string): InspectLocalState {
  let state = inspectStates.get(scopeKey);
  if (!state) {
    state = {
      historyOpen: false,
      pins: new Set<number>(),
      dismissed: new Set<number>(),
      opened: new Set<number>(),
      identity: undefined,
      toastSequences: [],
      lastSequence: -1,
    };
    inspectStates.set(scopeKey, state);
  }
  return state;
}

const PREVIEW_MATTER_ROWS = 3;

const isMatterOnly = (look: Inspection): boolean => look.matter != null && !(look.lines?.length);

function compactMatterMeasure(phase: string, entry: MatterRow): string {
  if (phase === "gas") return kpa(entry.measure ?? 0);
  if (phase === "suspended") return mass(entry.measure ?? 0);
  return liters(entry.measure ?? 0);
}

/** Compact substance swatch preview for collapsed inspection toasts. */
function compactMatterPreview(id: string, block: MatterBlock): UiNode {
  const entries: { phase: string; entry: MatterRow }[] = [];
  for (const state of block.states ?? []) {
    for (const entry of state.rows ?? []) {
      entries.push({ phase: state.phase, entry });
    }
  }
  const shown = entries.slice(0, PREVIEW_MATTER_ROWS);
  const extra = entries.length - shown.length;
  return column(
    id,
    some(
      text(`${id}/temp`, kelvin(block.temperature_k ?? 0), ["hint"]),
      ...shown.map(({ phase, entry }, index) => {
        const paint = entry.color ? color(entry.color) : undefined;
        return row(
          `${id}/row/${index}`,
          some(
            paint
              ? { id: `${id}/row/${index}/dot`, type: "panel" as const, class: ["dot"], style: { backgroundColor: paint } } // theme-lint: allow the substance's own color
              : null,
            text(`${id}/row/${index}/name`, entry.name, ["mname"]),
            text(`${id}/row/${index}/value`, compactMatterMeasure(phase, entry), ["mval"]),
          ),
          { cls: ["mrow"] },
        );
      }),
      extra > 0 ? text(`${id}/more`, S.tfs("ui.look.matter_more", { count: extra }), ["hint"]) : null,
    ),
    { cls: ["matter"] },
  );
}

function inspectionCard(
  look: Inspection,
  history: boolean,
  scope: HudScope,
  local: InspectLocalState,
): UiNode {
  const id = scopeId(scope, `${history ? "history" : "inspect"}/${look.sequence}`);
  const pinned = local.pins.has(look.sequence);
  // A toast shows two complete lines (plus a compact matter preview when
  // present) and offers the rest; the history window and an expanded receipt
  // show every disclosed line and the full matter breakdown.
  const open = history || local.opened.has(look.sequence);
  const lines = look.lines ?? [];
  const matter = look.matter ?? null;
  const expandable = !history && (lines.length > 2 || matter !== null);
  return {
    ...Pane(id, some(
      row(`${id}/head`, some(
        // The whole thing as it stands, when the client composed one for
        // this receipt; its base sprite otherwise. Never a blank frame:
        // with neither, the header keeps its 24px square, so every title
        // in the stack starts on the same line.
        look.appearance
          ? {
              id: `${id}/icon`, type: "image" as const,
              appearance: look.appearance, class: ["inspect-icon"],
            }
          : look.sprite
            ? icon(`${id}/icon`, look.sprite, "", ["inspect-icon"])
            : panel(`${id}/icon`, [], { cls: ["inspect-blank"] }),
        text(
          `${id}/title`,
          look.title.startsWith("lunatic/tfs:") ? t(look.title) : look.title,
          ["inspect-title"],
        ),
        press(`${id}/pin`, S.tfs(pinned ? "ui.look.unpin" : "ui.look.pin"), () => {
          if (pinned) local.pins.delete(look.sequence); else if (local.pins.size < 3) {
            local.pins.add(look.sequence);
            local.dismissed.delete(look.sequence);
            if (!local.toastSequences.includes(look.sequence)) local.toastSequences.push(look.sequence);
          }
          return undefined;
        }, { variant: pinned ? "selected" : "default" }),
        press(`${id}/close`, S.CLOSE_MARK, () => {
          local.dismissed.add(look.sequence); local.pins.delete(look.sequence); local.opened.delete(look.sequence);
          return undefined;
        }, { variant: "ghost", cls: ["btn-chrome-close"] }),
      ), { cls: ["inspect-head"] }),
      lines.length || !matter
        ? (open
            ? Stack(`${id}/lines`, examineLines(lines, id), { dir: "column", gap: 3 })
            : column(`${id}/lines`, examineLines(lines.slice(0, 2), id), { cls: ["inspect-body"] }))
        : null,
      matter
        ? (open ? matterBlock(`${id}/matter`, matter) : compactMatterPreview(`${id}/matter`, matter))
        : null,
      expandable
        ? press(`${id}/full`, S.tfs(open ? "ui.look.read_less" : "ui.look.read_full"), () => {
            if (open) local.opened.delete(look.sequence); else local.opened.add(look.sequence);
            return undefined;
          }, { variant: "ghost", cls: ["inspect-full"] })
        : null,
    ), { cls: ["inspect-toast"] }),
    // An opened toast is being read: it waits for the close press.
    ...(!pinned && !history && !open ? { expires: 8450, fade: 450, pauseExpiry: true } : {}),
  };
}

export function inspectionPanels(view: GameplayView, scope: HudScope = MAIN_HUD_SCOPE): UiNode[] {
  const local = inspectState(scope.scopeKey);
  const state = view.state ?? {};
  const out: UiNode[] = [];
  if (local.identity !== state.identity?.you || !state.inspections?.length) {
    local.pins.clear(); local.dismissed.clear(); local.opened.clear(); local.historyOpen = false;
    local.identity = state.identity?.you;
    local.toastSequences = []; local.lastSequence = -1;
  }
  const records = state.inspections ?? [];
  // Keep the first receipt when malformed input repeats a sequence.
  const firstBySequence = new Map<number, Inspection>();
  for (const look of records) {
    const sequence = look.sequence;
    if (!firstBySequence.has(sequence)) firstBySequence.set(sequence, look);
  }
  for (const sequence of local.pins) if (!firstBySequence.has(sequence)) local.pins.delete(sequence);
  for (const sequence of local.dismissed) if (!firstBySequence.has(sequence)) local.dismissed.delete(sequence);
  for (const sequence of local.opened) if (!firstBySequence.has(sequence)) local.opened.delete(sequence);
  const newest = [...records].reverse();
  for (const sequence of [...local.pins]) {
    const pinned = firstBySequence.get(sequence);
    const refreshed = pinned && newest.find((look) =>
      look.title === pinned.title && look.sprite === pinned.sprite && isMatterOnly(look) === isMatterOnly(pinned),
    );
    if (refreshed && refreshed.sequence !== sequence) {
      local.pins.delete(sequence);
      local.pins.add(refreshed.sequence);
      local.dismissed.delete(refreshed.sequence);
      const slot = local.toastSequences.indexOf(sequence);
      if (slot !== -1) {
        if (local.toastSequences.includes(refreshed.sequence)) local.toastSequences.splice(slot, 1);
        else local.toastSequences[slot] = refreshed.sequence;
      }
    }
  }
  for (const look of records) if (look.sequence > local.lastSequence) {
    local.lastSequence = look.sequence;
    if (isMatterOnly(look)) continue;
    local.toastSequences = local.toastSequences.filter((sequence) => {
      const held = firstBySequence.get(sequence);
      return held !== undefined && (held.title !== look.title || held.sprite !== look.sprite || isMatterOnly(held));
    });
    local.toastSequences.push(look.sequence);
  }
  const candidates = newest.filter((look) => local.toastSequences.includes(look.sequence) && !local.dismissed.has(look.sequence));
  const recent = [...candidates.filter((look) => local.pins.has(look.sequence)), ...candidates.filter((look) => !local.pins.has(look.sequence))].slice(0, 3);
  local.toastSequences = recent.map((look) => look.sequence);
  // The way back into the shift's whole record sits UNDER the stack: a
  // toast arriving must not push the row a hand is already reaching for.
  if (records.length) out.push(column(scopeId(scope, "inspection-stack"), [
    ...recent.map((look) => inspectionCard(look, false, scope, local)),
    press(scopeId(scope, "inspection-history"), S.inspectHistory(records.length), () => { local.historyOpen = !local.historyOpen; return undefined; }, {
      variant: "ghost", cls: ["inspect-history-row"],
    }),
  ], { cls: ["hudgroup", "inspect-stack", ...(scope.inViewport ? ["remote-inspect-stack"] : [])], style: { width: "100%" } }));
  if (local.historyOpen) {
    const historyId = scopeId(scope, "inspection-history-window");
    const close = press(scopeId(scope, "inspection-history-close"), S.CLOSE_MARK, () => { local.historyOpen = false; return undefined; }, { variant: "ghost", cls: ["at-end", "btn-chrome-close"] });
    if (scope.inViewport) {
      out.push(screen(historyId, {
        toolbar: [
          text(`${historyId}/title`, S.tfs("ui.look.history"), ["titlebar-title", "grow"]),
          close,
        ],
        body: newest.map((look) => inspectionCard(look, true, scope, local)),
      }, {
        cls: ["pane", "remote-history-pane"],
        style: { width: "100%", maxHeight: 170 },
      }));
    } else {
      out.push({
        ...screen(historyId, {
          toolbar: [close],
          body: newest.map((look) => inspectionCard(look, true, scope, local)),
        }, { cls: ["pane"] }),
        window: { key: "inspection-history", title: S.tfs("ui.look.history"), width: 360, height: 520 },
      });
    }
  }
  return out;
}

/** One row per line, one text run per span, each in the color sent. */
function examineLines(
  lines: { spans: { text: string; color?: string | null }[] }[],
  id: string,
): UiNode[] {
  if (!lines.length) return [text(`${id}/empty`, S.NOTHING_MORE, ["hint"])];
  return lines.map((line, index) =>
    Stack(
      `${id}/line/${index}`,
      (line?.spans ?? []).map((span, place) => {
        const paint = span?.color ? color(span.color) : undefined;
        return {
          id: `${id}/line/${index}/${place}`,
          type: "text" as const,
          text: span?.text ?? "",
          class: ["said"],
          ...(paint ? { style: { color: paint } } : {}), // theme-lint: allow the span's own color
        };
      }),
      { cls: ["line"], gap: 0 },
    ),
  );
}
