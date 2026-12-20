// Pack wrapper over `@lunatic/ui`'s `RangeControl`: binds slider, step,
// bookmark chip, and manual numeric input events through `ui/view.ts`,
// provides localized labels and unit-aware bookmark presets, and preserves
// the `<id>/value` input id expected by pack specs.
import type { SliderBookmark, SliderScale, UiNode } from "@lunatic/ui";
import { RangeControl, Stack } from "@lunatic/ui";
import { bind, entry, press, row, text, type Command } from "../view";
import * as S from "../strings";

export type { SliderBookmark, SliderScale };

export const WATER_FREEZE_K = 273.15;
export const WATER_BOIL_K = 373.15;
export const ONE_ATM_KPA = 101.325;
export const MAX_DIAL_ACTION_BYTES = 16;

const MAX_DIAL_DECIMALS = 6;

function decimalPlaces(value: number): number {
  if (!Number.isFinite(value) || value === 0) return 0;
  const abs = Math.abs(value);
  const text = Number(abs.toPrecision(10)).toString();
  const expIndex = text.indexOf("e");
  if (expIndex !== -1) {
    const mantissa = text.slice(0, expIndex);
    const exp = Number(text.slice(expIndex + 1));
    const dot = mantissa.indexOf(".");
    const fracLen = dot === -1 ? 0 : mantissa.length - dot - 1;
    return Math.max(0, fracLen - exp);
  }
  const dot = text.indexOf(".");
  return dot === -1 ? 0 : text.length - dot - 1;
}

function roundToDecimals(value: number, decimals: number): number {
  if (!Number.isFinite(value) || Math.abs(value) >= 1e15) return value;
  const places = Math.max(0, Math.min(MAX_DIAL_DECIMALS, Math.trunc(decimals)));
  const rounded = Number(value.toFixed(places));
  return Object.is(rounded, -0) ? 0 : rounded;
}

function cleanDivided(value: number, factor: number): number {
  const scaled = value / factor;
  if (!Number.isFinite(scaled) || scaled === 0) return 0;
  const cleaned = Number(scaled.toPrecision(12));
  return Object.is(cleaned, -0) ? 0 : cleaned;
}

function trimFixed(value: number, decimals: number): string {
  const fixed = value.toFixed(decimals);
  const trimmed = decimals > 0 ? fixed.replace(/(\.\d*?[1-9])0+$|\.0+$/, "$1") : fixed;
  return trimmed === "-0" ? "0" : trimmed;
}

/**
 * Formats a dial value for script action payloads: strips IEEE-754 drift,
 * drops trailing fractional zeros (up to `maxDecimals` places), normalizes
 * `-0` to `"0"`, and keeps the string within `maxBytes` (the 16-byte server
 * script-action limit).
 */
export function formatDialValue(
  value: number,
  maxDecimals = MAX_DIAL_DECIMALS,
  maxBytes = MAX_DIAL_ACTION_BYTES,
): string {
  if (!Number.isFinite(value)) return "0";
  const clean = Object.is(value, -0) ? 0 : value;
  if (Math.abs(clean) < 1e12) {
    const cap = Math.max(0, Math.min(MAX_DIAL_DECIMALS, Math.trunc(maxDecimals)));
    for (let d = cap; d >= 0; d -= 1) {
      const formatted = trimFixed(clean, d);
      if (formatted.length <= maxBytes) return formatted;
    }
  }
  for (let p = 10; p >= 1; p -= 1) {
    const formatted = clean
      .toPrecision(p)
      .replace(/(\.\d*?[1-9])0+(?=e|$)|\.0+(?=e|$)/, "$1");
    if (formatted.length <= maxBytes) return formatted === "-0" ? "0" : formatted;
  }
  return clean.toExponential(0).slice(0, maxBytes);
}

export interface RangeDialOpts {
  /** Human-readable control label. */
  label: string;
  /** Current value in stored units. */
  value: number;
  /** Lower bound in stored units. */
  min: number;
  /** Upper bound in stored units; omit or null for one-sided dials (falls back to manual entry). */
  max?: number | null;
  /** Increment in stored units (defaults to `1`). */
  step?: number | null;
  /** Decimal places for formatting displayed values (defaults to `0`). */
  decimals?: number | null;
  /** Unit suffix shown in the range hint and used to select default bookmarks (e.g. `"K"`, `"kPa"`, `"L/s"`, `"W"`). */
  unit?: string;
  /** Multiplier converting stored values to display units (e.g. `100` for fraction -> `%`; defaults to `1`). */
  displayScale?: number;
  /** Slider track grading scale (`"linear" | "logit" | "probit"`; defaults to `"linear"`). */
  scale?: SliderScale;
  /** Explicit bookmarks in display units (filtered to `[min, max]`). Omit for unit-aware defaults; pass `[]` for none. */
  bookmarks?: readonly SliderBookmark[];
  /** Keep the manual `- [numeric input] +` row alongside the slider (defaults to `true`). */
  manualInput?: boolean;
  /** Show clickable bookmark preset chips below the slider when labeled bookmarks exist (defaults to `true` when any exist). */
  showBookmarkChips?: boolean;
  /** Disable all controls (`true` when inactive / read-only). */
  disabled?: boolean;
  /** Read-only slider state. */
  readonly?: boolean;
  /** Slider drag debounce in ms (defaults to `120`). */
  debounceMs?: number;
  /** Manual input `submitOnly` flag (defaults to `false` so both `change` and `submit` commit). */
  submitOnly?: boolean;
  /** Optional node/event id override for the manual numeric input (defaults to `${id}/value`). */
  inputId?: string;
  /** Optional node/event id override for the jump-to-min button (defaults to `${id}/min`). */
  minId?: string;
  /** Optional node/event id override for the decrease button (defaults to `${id}/lower`). */
  lowerId?: string;
  /** Optional node/event id override for the increase button (defaults to `${id}/raise`). */
  raiseId?: string;
  /** Optional node/event id override for the jump-to-max button (defaults to `${id}/max`). */
  maxId?: string;
  /** Extra classes on the outer card. */
  cls?: string[];
  /** Commit callback receiving the target value in stored units. */
  onCommit: (storedValue: number) => Command | undefined;
}

/** Filters bookmarks to finite values inside `[min, max]`. */
export function filterBookmarks(
  marks: readonly SliderBookmark[],
  min: number,
  max: number,
): SliderBookmark[] {
  return marks.filter(
    (mark) => Number.isFinite(mark.value) && mark.value >= min && mark.value <= max,
  );
}

/** Standard temperature bookmarks (water freezing and boiling points in K), filtered to `[min, max]`. */
export function temperatureBookmarks(min: number, max: number): SliderBookmark[] {
  return filterBookmarks(
    [
      { value: WATER_FREEZE_K, label: S.SLIDER_WATER_FREEZE },
      { value: WATER_BOIL_K, label: S.SLIDER_WATER_BOIL },
    ],
    min,
    max,
  );
}

/** Standard pressure bookmarks (1 atm in kPa), filtered to `[min, max]`. */
export function pressureBookmarks(min: number, max: number): SliderBookmark[] {
  return filterBookmarks(
    [{ value: ONE_ATM_KPA, label: S.SLIDER_ONE_ATM }],
    min,
    max,
  );
}

/** Selects unit-aware default bookmarks filtered to `[min, max]`. */
export function unitBookmarks(
  unit: string | undefined,
  min: number,
  max: number,
): SliderBookmark[] {
  if (!unit) return [];
  const trimmed = unit.trim();
  if (trimmed === "K" || trimmed === S.tfs("ui.pipe.unit_k")) {
    return temperatureBookmarks(min, max);
  }
  if (
    trimmed === "kPa"
    || trimmed === S.tfs("ui.pipe.unit_kpa")
    || trimmed === S.tfs("ui.scrubber.unit_kpa")
  ) {
    return pressureBookmarks(min, max);
  }
  return [];
}

/**
 * Renders a bound `RangeControl` slider + bookmark ticks/chips + persistent
 * manual `- [input] +` controls. Falls back to manual controls when `max` is
 * absent or not greater than `min`.
 */
export function rangeDial(id: string, opts: RangeDialOpts): UiNode {
  const factor =
    typeof opts.displayScale === "number" && Number.isFinite(opts.displayScale) && opts.displayScale > 0
      ? opts.displayScale
      : 1;
  const storedStep =
    typeof opts.step === "number" && Number.isFinite(opts.step) && opts.step > 0
      ? opts.step
      : 1;
  const places =
    typeof opts.decimals === "number" && Number.isInteger(opts.decimals) && opts.decimals >= 0
      ? opts.decimals
      : 0;
  const rawStored = Number.isFinite(opts.value) ? opts.value : opts.min;
  const hasMax =
    typeof opts.max === "number" && Number.isFinite(opts.max) && opts.max > opts.min;
  const maxStored = hasMax ? (opts.max as number) : undefined;
  const clampStored = (stored: number): number =>
    Math.max(opts.min, maxStored !== undefined ? Math.min(maxStored, stored) : stored);
  const displayExtraDecimals = factor > 1 ? Math.ceil(Math.log10(factor)) : 0;
  const stepDecimals = Math.min(
    MAX_DIAL_DECIMALS,
    Math.max(decimalPlaces(storedStep), places + displayExtraDecimals),
  );
  const stepStored = (delta: number): number =>
    clampStored(roundToDecimals(rawStored + delta, stepDecimals));

  const shownMin = opts.min * factor;
  const shownMax = maxStored !== undefined ? maxStored * factor : undefined;
  const shownValue = rawStored * factor;
  const shownStep = storedStep * factor;
  const formatShown = (shown: number): string => shown.toFixed(places);
  const unit = opts.unit ?? "";
  const rangeLabel = shownMax !== undefined
    ? S.range(formatShown(shownMin), formatShown(shownMax), unit)
    : S.rangeFrom(formatShown(shownMin), unit);

  const disabled = Boolean(opts.disabled);
  const locked = Boolean(opts.disabled || opts.readonly);
  const inputId = opts.inputId ?? `${id}/value`;
  const minId = opts.minId ?? `${id}/min`;
  const lowerId = opts.lowerId ?? `${id}/lower`;
  const raiseId = opts.raiseId ?? `${id}/raise`;
  const maxId = opts.maxId ?? `${id}/max`;

  // Degenerate or one-sided bounds cannot mount a `slider` node (`min < max`).
  if (maxStored === undefined || shownMax === undefined || !(shownMin < shownMax)) {
    return Stack(
      id,
      [
        row(
          `${id}/head`,
          [
            text(`${id}/label`, opts.label, ["grow", "list-label"]),
            text(`${id}/range`, rangeLabel, ["hint"]),
          ],
          { cls: ["list-row"] },
        ),
        Stack(
          `${id}/manual`,
          [
            press(minId, "<<", () => opts.onCommit(opts.min), {
              label: S.MIN,
              cls: ["btn-glyph"],
              disabled: locked || rawStored <= opts.min,
            }),
            press(lowerId, S.LOWER, () => opts.onCommit(stepStored(-storedStep)), {
              disabled: locked || rawStored <= opts.min,
            }),
            entry(
              inputId,
              formatShown(shownValue),
              (typed) => {
                const trimmed = typed.trim();
                if (trimmed === "") return undefined;
                const wanted = Number(trimmed);
                return Number.isFinite(wanted)
                  ? opts.onCommit(factor === 1 ? wanted : cleanDivided(wanted, factor))
                  : undefined;
              },
              { cls: ["num"], disabled: locked, label: opts.label, submitOnly: opts.submitOnly ?? false },
            ),
            press(raiseId, S.RAISE, () => opts.onCommit(stepStored(storedStep)), {
              disabled: locked || (maxStored !== undefined && rawStored >= maxStored),
            }),
          ],
          { align: "center", gap: 4 },
        ),
      ],
      { dir: "column", gap: 4, cls: ["card", ...(opts.cls ?? [])] },
    );
  }

  const bookmarks = opts.bookmarks !== undefined
    ? filterBookmarks(opts.bookmarks, shownMin, shownMax)
    : unitBookmarks(opts.unit, shownMin, shownMax);

  const sliderEvent = bind(`${id}/slider`, (e) => {
    const parsed = Number(e.value);
    return Number.isFinite(parsed)
      ? opts.onCommit(clampStored(roundToDecimals(parsed / factor, stepDecimals)))
      : undefined;
  });
  const inputEvent = bind(inputId, (e) => {
    const trimmed = (e.value ?? "").trim();
    if (trimmed === "") return undefined;
    const parsed = Number(trimmed);
    // Typed manual input goes through unclamped so the server validates bounds.
    return Number.isFinite(parsed)
      ? opts.onCommit(factor === 1 ? parsed : cleanDivided(parsed, factor))
      : undefined;
  });
  const minEvent = bind(minId, () => opts.onCommit(opts.min));
  const lowerEvent = bind(lowerId, () => opts.onCommit(stepStored(-storedStep)));
  const raiseEvent = bind(raiseId, () => opts.onCommit(stepStored(storedStep)));
  const maxEvent = bind(maxId, () => opts.onCommit(maxStored));

  const showBookmarkChips =
    opts.showBookmarkChips ?? bookmarks.some((mark) => Boolean(mark.label));
  if (showBookmarkChips) {
    bookmarks.forEach((mark, index) => {
      if (mark.label) {
        bind(`${id}/bookmark/${index}`, () =>
          opts.onCommit(
            clampStored(factor === 1 ? mark.value : cleanDivided(mark.value, factor)),
          ),
        );
      }
    });
  }

  const clampedShown = Math.max(shownMin, Math.min(shownMax, shownValue));
  const control = RangeControl(id, {
    label: opts.label,
    rangeLabel,
    value: clampedShown,
    min: shownMin,
    max: shownMax,
    step: shownStep,
    scale: opts.scale ?? "linear",
    bookmarks,
    manualInput: opts.manualInput ?? true,
    showBookmarkChips,
    disabled,
    readonly: opts.readonly,
    format: formatShown,
    inputValue: formatShown(shownValue),
    event: id,
    sliderEvent,
    inputEvent,
    minEvent,
    lowerEvent,
    raiseEvent,
    maxEvent,
    debounceMs: opts.debounceMs ?? 120,
    submitOnly: opts.submitOnly ?? false,
    minLabel: S.MIN,
    lowerLabel: S.LOWER,
    raiseLabel: S.RAISE,
    maxLabel: S.MAX,
    minDisabled: locked || rawStored <= opts.min,
    lowerDisabled: rawStored <= opts.min,
    raiseDisabled: rawStored >= maxStored,
    maxDisabled: locked || rawStored >= maxStored,
    cls: opts.cls,
  });

  // Align child control ids with pack conventions (`<id>/value` for specs) and
  // apply the station's `.entry` well styling to the manual numeric field.
  return {
    ...control,
    children: control.children?.map((child) => {
      if (child.id !== `${id}/manual`) return child;
      return {
        ...child,
        children: child.children?.map((part) => {
          if (part.id === `${id}/min`) return { ...part, id: minId };
          if (part.id === `${id}/lower`) return { ...part, id: lowerId };
          if (part.id === `${id}/raise`) return { ...part, id: raiseId };
          if (part.id === `${id}/max`) return { ...part, id: maxId };
          if (part.id === `${id}/input`) {
            return {
              ...part,
              id: inputId,
              class: [...(part.class ?? []), "entry"],
            };
          }
          return part;
        }),
      };
    }),
  };
}
