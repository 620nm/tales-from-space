// Looking at things: the receipt toasts down the left edge and the
// window holding the whole record, whose runs wear the colors the
// server wrote them in. The hover card and the menu over a tile are the
// overlay package's, in `overlay/main.tsx`.
import type { UiNode } from "@lunatic/ui";
import { color, Pane, Stack, t } from "@lunatic/ui";
import type { MatterBlock, MatterRow } from "./document-model";
import type { GameplayView } from "./model";
import { kelvin, kpa, liters, mass, matterBlock } from "./matter-block";
import { column, icon, panel, press, row, screen, some, text } from "./view";
import * as S from "./strings";

type Inspection = NonNullable<GameplayView["state"]["inspections"]>[number];
let historyOpen = false;
const pins = new Set<number>();
const dismissed = new Set<number>();
const opened = new Set<number>();
let identity: number | null | undefined;
let toastSequences: number[] = [];
let lastSequence = -1;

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

function inspectionCard(look: Inspection, history = false): UiNode {
  const id = `${history ? "history" : "inspect"}/${look.sequence}`;
  const pinned = pins.has(look.sequence);
  // A toast shows two complete lines (plus a compact matter preview when
  // present) and offers the rest; the history window and an expanded receipt
  // show every disclosed line and the full matter breakdown.
  const open = history || opened.has(look.sequence);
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
          if (pinned) pins.delete(look.sequence); else if (pins.size < 3) {
            pins.add(look.sequence);
            dismissed.delete(look.sequence);
            if (!toastSequences.includes(look.sequence)) toastSequences.push(look.sequence);
          }
          return undefined;
        }, { variant: pinned ? "selected" : "default" }),
        press(`${id}/close`, S.CLOSE_MARK, () => {
          dismissed.add(look.sequence); pins.delete(look.sequence); opened.delete(look.sequence);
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
            if (open) opened.delete(look.sequence); else opened.add(look.sequence);
            return undefined;
          }, { variant: "ghost", cls: ["inspect-full"] })
        : null,
    ), { cls: ["inspect-toast"] }),
    // An opened toast is being read: it waits for the close press.
    ...(!pinned && !history && !open ? { expires: 8450, fade: 450, pauseExpiry: true } : {}),
  };
}

export function inspectionPanels(view: GameplayView): UiNode[] {
  const state = view.state ?? {};
  const out: UiNode[] = [];
  if (identity !== state.identity?.you || !state.inspections?.length) {
    pins.clear(); dismissed.clear(); opened.clear(); historyOpen = false;
    identity = state.identity?.you;
    toastSequences = []; lastSequence = -1;
  }
  const records = state.inspections ?? [];
  const live = new Set(records.map((look) => look.sequence));
  for (const sequence of pins) if (!live.has(sequence)) pins.delete(sequence);
  for (const sequence of dismissed) if (!live.has(sequence)) dismissed.delete(sequence);
  for (const sequence of opened) if (!live.has(sequence)) opened.delete(sequence);
  const newest = [...records].reverse();
  for (const sequence of [...pins]) {
    const pinned = records.find((look) => look.sequence === sequence);
    const refreshed = pinned && newest.find((look) =>
      look.title === pinned.title && look.sprite === pinned.sprite && isMatterOnly(look) === isMatterOnly(pinned),
    );
    if (refreshed && refreshed.sequence !== sequence) {
      pins.delete(sequence);
      pins.add(refreshed.sequence);
      dismissed.delete(refreshed.sequence);
      const slot = toastSequences.indexOf(sequence);
      if (slot !== -1) {
        if (toastSequences.includes(refreshed.sequence)) toastSequences.splice(slot, 1);
        else toastSequences[slot] = refreshed.sequence;
      }
    }
  }
  for (const look of records) if (look.sequence > lastSequence) {
    lastSequence = look.sequence;
    if (isMatterOnly(look)) continue;
    toastSequences = toastSequences.filter((sequence) => {
      const held = records.find((record) => record.sequence === sequence);
      return held && (held.title !== look.title || held.sprite !== look.sprite || isMatterOnly(held));
    });
    toastSequences.push(look.sequence);
  }
  const candidates = newest.filter((look) => toastSequences.includes(look.sequence) && !dismissed.has(look.sequence));
  const recent = [...candidates.filter((look) => pins.has(look.sequence)), ...candidates.filter((look) => !pins.has(look.sequence))].slice(0, 3);
  toastSequences = recent.map((look) => look.sequence);
  // The way back into the shift's whole record sits UNDER the stack: a
  // toast arriving must not push the row a hand is already reaching for.
  if (records.length) out.push(column("inspection-stack", [
    ...recent.map((look) => inspectionCard(look)),
    press("inspection-history", S.inspectHistory(records.length), () => { historyOpen = !historyOpen; return undefined; }, {
      variant: "ghost", cls: ["inspect-history-row"],
    }),
  ], { cls: ["hudgroup", "inspect-stack"], style: { width: "100%" } }));
  if (historyOpen) out.push({
    ...screen("inspection-history-window", {
      toolbar: [press("inspection-history-close", S.CLOSE_MARK, () => { historyOpen = false; return undefined; }, { variant: "ghost", cls: ["at-end", "btn-chrome-close"] })],
      body: newest.map((look) => inspectionCard(look, true)),
    }, { cls: ["pane"] }),
    window: { key: "inspection-history", title: S.tfs("ui.look.history"), width: 360, height: 520 },
  });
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
