// Voice color and per-speaker speech bubble stacking over the station.
//
// The color a voice wears is ported from tgstation's `colorize_string`
// (code/__HELPERS/colors.dm:118-153) so a speaker keeps one pastel hue
// wherever they are heard. The band is tg's own
// (code/__DEFINES/colors.dm:536-539); only the hash differs, because a
// UI guest has neither md5 nor a round id to salt one with.
//
// Bubbles are lettering, not boxes (tgstation `interface/skin.dmf:79`
// `.maptext`, `code/datums/chatmessage.dm:1-18`). Each speaker's bounded
// queue (`docs/pack-ui/surfaces.md` §Speech rows) stacks in one bottom-
// anchored column over their entity: oldest line at the top, newest at
// the bottom nearest the speaker, each bubble expiring independently.
import type { UiNode } from "@lunatic/ui";
import { color } from "@lunatic/ui";
import type { SpeechRow } from "./model";
import { MAIN_HUD_SCOPE, type HudScope } from "./hud-scope";
import { column, row, some, text } from "./view";
import * as S from "./strings";

/** tg `CM_COLOR_SAT_MIN`/`MAX`, `CM_COLOR_LUM_MIN`/`MAX`. */
const SAT_MIN = 0.6;
const SAT_MAX = 0.7;
const LUM_MIN = 0.65;
const LUM_MAX = 0.75;

/** Engine per-speaker speech queue cap (`docs/pack-ui/surfaces.md`). */
export const SPEECH_PER_SPEAKER = 4;
/** Engine total speech row cap across all speakers. */
export const SPEECH_ROWS = 64;

// tg CHAT_MESSAGE_SPAWN_TIME (0.2s) fades linearly
// (tgstation/code/datums/chatmessage.dm:293); this pack pairs that fade with
// its own 8px rise. tg CHAT_MESSAGE_LIFESPAN is 5s and CHAT_MESSAGE_EOL_FADE
// the last 0.7s of it, which is exactly what the host does to an expiring node
// — so the lifetime is the whole 5s.
export const SPEECH_LIFESPAN_MS = 5000;

export interface SpeakerSpeechStack {
  speakerId: number;
  /** Retained lines for this speaker, oldest first (top) to newest last (bottom). */
  rows: SpeechRow[];
}

// tg reads three bytes out of `md5(name + round_id)` at a per-round
// offset. A 32-bit FNV-1a over the name stands in: same three bytes,
// same spread, stable for the life of the pack rather than the round.
function digest(name: string): [number, number, number] {
  let hash = 0x811c9dc5;
  for (let index = 0; index < name.length; index += 1) {
    const code = name.charCodeAt(index);
    hash = Math.imul(hash ^ (code & 0xff), 0x01000193) >>> 0;
    hash = Math.imul(hash ^ (code >>> 8), 0x01000193) >>> 0;
  }
  return [(hash >>> 24) & 0xff, (hash >>> 16) & 0xff, (hash >>> 8) & 0xff];
}

const hex = (value: number): string =>
  Math.max(0, Math.min(255, Math.round(value)))
    .toString(16)
    .padStart(2, "0");

/**
 * A six-digit lowercase hex the style grammar accepts, hashed from a
 * speaker's name. tg darkens the same color by 0.85/0.85 for italics
 * only; nothing on this wire is italic, so only the plain one is ported.
 */
export function voiceColor(name: string): string {
  const [bh, bs, bl] = digest(name);
  const h = bh * (360 / 255);
  const s = (bs >> 2) * ((SAT_MAX - SAT_MIN) / 63) + SAT_MIN;
  const l = (bl >> 2) * ((LUM_MAX - LUM_MIN) / 63) + LUM_MIN;
  const c = (1 - Math.abs(2 * l - 1)) * s;
  // BYOND's `%` truncates both operands, so tg's `(h / 60) % 2` is 0 in
  // even sectors and 1 in odd ones: six flat pastels, not a wheel.
  const x = c * (1 - Math.abs((Math.trunc(h / 60) % 2) - 1));
  const m = l - c * 0.5;
  // tg's `round(h / 60)` floors, so its hue of exactly 360 falls off the
  // end of the switch and answers null. Folding that sixth sector back
  // onto the fifth is the one repair this port makes.
  const sector = Math.min(5, Math.floor(h / 60));
  const hi = (c + m) * 255;
  const mid = (x + m) * 255;
  const lo = m * 255;
  const wheel: [number, number, number][] = [
    [hi, mid, lo],
    [mid, hi, lo],
    [lo, hi, mid],
    [lo, mid, hi],
    [mid, lo, hi],
    [hi, lo, mid],
  ];
  // `sector` is clamped to 0..5 above, so the index cannot miss.
  const [r, g, b] = wheel[sector]!;
  return `#${hex(r)}${hex(g)}${hex(b)}`;
}

function validSpeechKey(row: SpeechRow): boolean {
  return Number.isFinite(row.id) && Number.isFinite(row.sequence);
}

// The host appends by revision. Only repair unordered or invalid input,
// sorting a private array stably so tied lines retain their arrival order.
function orderedSpeech(rows: readonly SpeechRow[]): readonly SpeechRow[] {
  let previous = -Infinity;
  for (const row of rows) {
    if (!row || !validSpeechKey(row) || row.sequence < previous) {
      return rows.filter(validSpeechKey).sort((a, b) => a.sequence - b.sequence);
    }
    previous = row.sequence;
  }
  return rows;
}

/**
 * Group speech rows by speaker while honoring the engine's bounded queue
 * (`perSpeaker` newest lines per speaker, `totalCap` across all speakers),
 * deduplicating repeated `(id, sequence)` entries and ordering each stack
 * oldest-first so bottom-anchoring places the newest line nearest its speaker.
 */
export function stackSpeechRows(
  rows: readonly SpeechRow[] | undefined,
  perSpeaker = SPEECH_PER_SPEAKER,
  totalCap = SPEECH_ROWS,
): SpeakerSpeechStack[] {
  if (!rows?.length || perSpeaker <= 0 || totalCap <= 0) return [];
  const kept: SpeechRow[] = [];
  const counts = new Map<number, number>();
  for (const entry of orderedSpeech(rows)) {
    const spoken = counts.get(entry.id) ?? 0;
    // Only a retained speaker in the final group can have a duplicate.
    const duplicate = spoken > 0 && kept[kept.length - 1].sequence === entry.sequence
      ? kept.findIndex((existing) => existing.id === entry.id && existing.sequence === entry.sequence)
      : -1;
    if (duplicate >= 0) {
      kept[duplicate] = entry;
      continue;
    }
    if (spoken >= perSpeaker) {
      const oldest = kept.findIndex((existing) => existing.id === entry.id);
      if (oldest >= 0) kept.splice(oldest, 1);
      counts.set(entry.id, Math.max(0, spoken - 1));
    } else if (kept.length >= totalCap) {
      const dropped = kept.shift();
      if (dropped) {
        const next = (counts.get(dropped.id) ?? 1) - 1;
        if (next > 0) counts.set(dropped.id, next);
        else counts.delete(dropped.id);
      }
    }
    kept.push(entry);
    counts.set(entry.id, (counts.get(entry.id) ?? 0) + 1);
  }

  const bySpeaker = new Map<number, SpeechRow[]>();
  for (const entry of kept) {
    const stack = bySpeaker.get(entry.id);
    if (stack) stack.push(entry);
    else bySpeaker.set(entry.id, [entry]);
  }
  const out: SpeakerSpeechStack[] = [];
  for (const [speakerId, speakerRows] of bySpeaker) {
    out.push({ speakerId, rows: speakerRows });
  }
  return out;
}

function speechBubble(speech: SpeechRow, stackId: string): UiNode {
  // A voice keeps one hue wherever it is heard; a name the wire left
  // empty falls back to the speaker's own id so the hue is still theirs.
  const paint = color(voiceColor(speech.name || String(speech.id)));
  const key = `${stackId}/${speech.sequence}`;
  return {
    ...row(
      key,
      some(
        speech.channel
          ? text(`${key}/chan`, S.channel(speech.channel), ["rune-chan"])
          : null,
        text(
          `${key}/text`,
          speech.whisper
            ? S.tfs("ui.comms.whispered", { text: speech.text })
            : speech.text,
          ["rune-said"],
          // theme-lint: allow the speaker's own hue
          paint ? { color: paint } : undefined,
        ),
      ),
      { cls: ["rune"], style: { motion: { name: "speech-spawn" } } },
    ),
    expires: SPEECH_LIFESPAN_MS,
  };
}

function watchPrefix(watch: string): string {
  return `speech/watch/${watch.length}/${watch}/`;
}

/** Partition the visible pane keys once. Each use still builds its own nodes. */
export function monitorSpeech(
  rows: readonly SpeechRow[] | undefined,
  panes: readonly { key: string }[],
): (watch: string) => UiNode[] {
  if (!rows?.length) return () => [];
  if (panes.length === 1) return (watch) => speechOverlays(rows, { watch });

  const buckets = new Map<string, SpeechRow[]>();
  for (const pane of panes) buckets.set(pane.key, []);
  rows.forEach((entry) => {
    const watch = entry.camera;
    if (watch !== undefined && (!watch || entry.id !== 0)) buckets.get(watch)?.push(entry);
  });
  return (watch) => speechStacks(buckets.get(watch), watch, watchPrefix(watch));
}

/** One entity-anchored vertical stack per speaker, newest line at the bottom. */
export function speechOverlays(
  rows: readonly SpeechRow[] | undefined,
  scope: HudScope | { watch: string } = MAIN_HUD_SCOPE,
): UiNode[] {
  const { watch, camera, prefix } = "watch" in scope
    ? { watch: scope.watch, camera: scope.watch, prefix: watchPrefix(scope.watch) }
    : { watch: undefined, camera: scope.camera, prefix: `${scope.prefix}speech/` };
  // Isolate local IDs before deduplication. Undisclosed viewport speakers
  // have no anchor, even when their line appears in the log.
  const visible = rows?.filter((entry) => entry.camera === watch && (!camera || entry.id !== 0));
  return speechStacks(visible, camera, prefix);
}

function speechStacks(
  visible: readonly SpeechRow[] | undefined,
  camera: string | undefined,
  prefix: string,
): UiNode[] {
  return stackSpeechRows(visible).map(({ speakerId, rows: speakerRows }) => {
    const stackId = `${prefix}${speakerId}`;
    return {
      ...column(
        stackId,
        speakerRows.map((speech) => speechBubble(speech, stackId)),
        { cls: ["rune-stack"] },
      ),
      anchor: camera ? `viewport:${camera}:${speakerId}` : String(speakerId),
    };
  });
}
