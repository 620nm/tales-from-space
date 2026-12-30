// Centered non-blocking world-hold notice over gameplay: renders either a
// calm staff pause card (optional verbatim operator message) or a destructive
// simulation progress card with a deterministic quote from `quotes.json`.
// Leaves `hud-comms` / `ui/chat.ts` visible, unobstructed and interactive.
import type { Json, UiNode, WorldHoldReport } from "@lunatic/ui";
import { clientReport } from "@lunatic/ui";
import type { GameplayView } from "../model";
import { column, panel, row, some, text } from "../view";
import * as S from "../strings";
import rawPauseQuotes from "./quotes.json";

export interface PauseQuote {
  readonly quote: string;
  readonly attribution: string;
}

const PAUSE_NOTICE_PREFIX = "lunatic/tfs:ui.pause.";

function parseQuotes(raw: unknown): readonly PauseQuote[] {
  if (!Array.isArray(raw)) return [];
  const out: PauseQuote[] = [];
  for (const entry of raw) {
    if (!entry || typeof entry !== "object" || Array.isArray(entry)) continue;
    const fields = entry as { quote?: unknown; attribution?: unknown };
    const quote = typeof fields.quote === "string" ? fields.quote.trim() : "";
    const attribution = typeof fields.attribution === "string" ? fields.attribution.trim() : "";
    if (quote) out.push({ quote, attribution });
  }
  return out;
}

const PAUSE_QUOTES: readonly PauseQuote[] = parseQuotes(rawPauseQuotes);

/** Deterministic quote lookup keyed by `hold_id`: steady during a hold, varied across holds. */
export function pauseQuoteFor(holdId: number): PauseQuote | null {
  if (!PAUSE_QUOTES.length) return null;
  const index = Math.abs(Math.trunc(holdId)) % PAUSE_QUOTES.length;
  return PAUSE_QUOTES[index] ?? null;
}

function simulationNoticeText(notice: string): string {
  if (notice.startsWith(PAUSE_NOTICE_PREFIX)) {
    const resolved = S.word(notice);
    if (resolved && resolved !== notice) return resolved;
  }
  return S.pauseCalculating();
}

function staffHoldChildren(hold: WorldHoldReport): UiNode[] {
  const message = hold.message?.trim() ?? "";
  return some(
    text("world-hold/title", S.pauseStaffTitle(), ["world-hold-title"]),
    message
      ? panel(
          "world-hold/callout",
          [text("world-hold/message", message, ["world-hold-message"])],
          { cls: ["world-hold-callout"] },
        )
      : null,
  );
}

function simulationHoldChildren(hold: WorldHoldReport): UiNode[] {
  const resuming = hold.stage === "resuming";
  const clampedPermille = resuming
    ? 1000
    : Math.max(0, Math.min(1000, Math.round(hold.progress_permille)));
  const fraction = clampedPermille / 1000;
  const percent = Math.round(clampedPermille / 10);
  const quote = pauseQuoteFor(hold.hold_id);
  return some(
    text("world-hold/title", simulationNoticeText(hold.notice), ["world-hold-title"]),
    row(
      "world-hold/meta",
      [
        text(
          "world-hold/stage",
          S.pauseStage(hold.stage),
          resuming ? ["world-hold-stage-label", "world-hold-stage-resuming"] : ["world-hold-stage-label"],
        ),
        text(
          "world-hold/percent",
          S.pausePercent(percent),
          resuming ? ["world-hold-percent", "world-hold-stage-resuming"] : ["world-hold-percent"],
        ),
      ],
      { cls: ["world-hold-meta"] },
    ),
    {
      id: "world-hold/progress",
      type: "progress",
      value: String(fraction),
      class: resuming
        ? ["world-hold-progress", "world-hold-progress-resuming"]
        : ["world-hold-progress"],
    },
    quote
      ? column(
          "world-hold/quote-box",
          some(
            text("world-hold/quote", S.pauseQuote(quote.quote), ["world-hold-quote"]),
            quote.attribution
              ? text("world-hold/attribution", S.pauseAttribution(quote.attribution), ["world-hold-attribution"])
              : null,
          ),
          { cls: ["world-hold-quote-box"] },
        )
      : null,
  );
}

/** Build the centered non-blocking world-hold overlay node for a validated report. */
export function renderWorldHoldModal(hold: WorldHoldReport): UiNode {
  const isStaff = hold.kind === "staff";
  const card = column(
    "world-hold",
    isStaff ? staffHoldChildren(hold) : simulationHoldChildren(hold),
    {
      cls: [
        "world-hold-card",
        isStaff ? "world-hold-staff" : "world-hold-simulation",
      ],
    },
  );
  return row(
    "world-hold-stage",
    [
      panel("world-hold-lead", [], { cls: ["world-hold-lead"] }),
      card,
      panel("world-hold-trail", [], { cls: ["world-hold-trail"] }),
    ],
    { cls: ["world-hold-stage"] },
  );
}

/** World-hold notice overlay when `state.client.world_hold` is active or settling; else `null`. */
export function worldHoldModal(view: GameplayView): UiNode | null {
  const hold = clientReport(view as unknown as Json)?.world_hold;
  if (!hold || (!hold.active && hold.stage !== "resuming")) return null;
  return renderWorldHoldModal(hold);
}
