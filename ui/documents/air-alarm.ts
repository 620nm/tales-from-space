// An air alarm's page (content/lib/atmos/air_alarm_panel.luau), drawn once for
// both ways in: the window a hand opens on the box, and the Controls page of a
// laptop's contact, whose view carries it under `alarm`. The machines beside
// the alarm are drawn under it by `documents-controls.ts`.
import type { Json, ListRow, Tone, UiNode } from "@lunatic/ui";
import { Check, Choice, ChoiceGrid, LabeledList, Notice, Section } from "@lunatic/ui";
import type {
  AirAlarmAction,
  AirAlarmBound,
  AirAlarmGas,
  AirAlarmLimit,
  AirAlarmReadout,
  AirAlarmSource,
  AirAlarmState,
  AirAlarmWord,
  DocumentIdentity,
} from "../document-model";
import { documentAction, scriptAction } from "../document-action";
import { renderLabel } from "../labels";
import { bind, column, panel, press, row, some, text } from "../view";
import * as S from "../strings";
import { actionNodes } from "./extras";
import { formatDialValue, rangeDial } from "./range-dial";

const BOUNDS = ["hazard_min", "warning_min", "warning_max", "hazard_max"] as const;
/** A valued act waits half a second on a document that streams live rows and is
 *  dropped, unanswered, inside it; a drag sends no faster than that. */
const DRAG_MS = 500;
const MODE_LABEL = "lunatic/tfs:ui.air_alarm.label.mode";

/** The metric whose sliders are open, by document scope id; never sent. */
export const alarmPages = new Map<string, string>();

/** The alarm's view inside a script's data: the whole of it in the alarm's own
 *  window, under `alarm` in a laptop's. */
export function airAlarmView(data: Json | undefined): AirAlarmState | undefined {
  if (!data || typeof data !== "object" || Array.isArray(data)) return undefined;
  const own = data as Record<string, Json>;
  const view = own.kind === "air_alarm" ? own : own.alarm;
  return view && typeof view === "object" && !Array.isArray(view)
    ? view as unknown as AirAlarmState
    : undefined;
}

/** A bare catalog key, or a typed label where the words carry a reading. */
const said = (word: AirAlarmWord | undefined): string =>
  typeof word === "string" ? S.word(word) : renderLabel(word);

/** A reading past a limit says so in words; its color only repeats them. */
const judged = (value: string, tone: Tone): string =>
  tone === "on" ? value : S.tfs("ui.air_alarm.value.past_limit", {
    value, alert: S.tfs(tone === "off" ? "ui.air_alarm.alert.hazard" : "ui.air_alarm.alert.warning"),
  });

/** A bare word already says what its tone does, but for a mode: which of them
 *  empty a room is nothing the page says in words, so none is colored. */
function readoutRow(reading: AirAlarmReadout): ListRow {
  const label = said(reading.label);
  const value = said(reading.value);
  if (reading.label === MODE_LABEL) return { label, value };
  return { label, value: typeof reading.value === "string" ? value : judged(value, reading.tone), tone: reading.tone };
}

function gasRow(gas: AirAlarmGas): ListRow {
  const value = S.tfs("ui.air_alarm.value.gas", {
    // Some gases hurt at a hundredth of a kilopascal.
    kpa: S.tfs("ui.pipe.kpa", { value: gas.kpa.toFixed(gas.kpa < 0.1 ? 3 : 2) }),
    pct: S.tfs("ui.air_alarm.value.percent", { value: (gas.share * 100).toFixed(1) }),
  });
  return { label: said(gas.label), value: judged(value, gas.tone), tone: gas.tone };
}

function sourceRow(id: string, source: AirAlarmSource): UiNode {
  return column(id, [
    row(`${id}/head`, [
      text(`${id}/name`, source.name, ["grow", "list-label"]),
      text(`${id}/address`, source.address, ["mono", "hint"]),
      text(`${id}/level`, S.tfs(`ui.air_alarm.alert.${source.level}`), ["list-value", `tone-${source.tone}`]),
    ], { cls: ["list-row"] }),
    row(`${id}/why`, [
      text(`${id}/causes`, source.causes.map(said).reduce((first, next) =>
        first ? S.tfs("ui.air_alarm.causes", { first, next }) : next, ""), ["list-label"]),
      text(`${id}/kpa`, S.tfs("ui.pipe.kpa", { value: source.kpa.toFixed(1) }), ["hint"]),
      text(`${id}/kelvin`, S.tfs("ui.pipe.kelvin", { value: source.kelvin.toFixed(1) }), ["hint"]),
    ], { cls: ["network-hub-sub"] }),
  ]);
}

function choices(
  id: string,
  key: string,
  doc: DocumentIdentity,
  actions: AirAlarmAction[],
  current: string | undefined,
  active: boolean,
): UiNode {
  return ChoiceGrid(`${id}/alarm/${key}`, actions.map((action) => {
    const node = `${id}/act/${action.key}`;
    return Choice(node, {
      label: said(action.label),
      selected: action.key === current,
      event: bind(node, documentAction(doc, action.key, {})),
      disabled: !active,
    });
  }));
}

const unitOf = (limit: AirAlarmLimit): string =>
  S.tfs(limit.unit === "k" ? "ui.pipe.unit_k" : "ui.pipe.unit_kpa");

/** How far a bound may move with the others where they are. */
function reach(limit: AirAlarmLimit, index: number): { low: number; high: number } {
  let { min: low, max: high } = limit;
  limit.bounds.forEach((other, place) => {
    if (!other.on) return;
    if (place < index) low = Math.max(low, other.value);
    if (place > index) high = Math.min(high, other.value);
  });
  return { low, high };
}

function boundControl(
  key: string,
  doc: DocumentIdentity,
  limit: AirAlarmLimit,
  index: number,
  bound: AirAlarmBound,
  label: string,
  active: boolean,
): UiNode {
  const { low, high } = reach(limit, index);
  const set = (value: string) => scriptAction(doc, "set_threshold", `${limit.metric} ${BOUNDS[index]} ${value}`);
  const none = `${key}/none`;
  const off = Check(none, S.tfs("ui.air_alarm.no_limit"), !bound.on, {
    label: S.tfs("ui.air_alarm.no_limit_for", { bound: label }),
    // Turned back on, a bound starts at the number the host keeps for it.
    event: bind(none, () => set(bound.on ? "off" : formatDialValue(bound.value))),
    disabled: !active,
  });
  if (!bound.on) return column(key, [text(`${key}/label`, label, ["list-label"]), off], { cls: ["card"] });
  // The switch stands in the slider's own card, whichever way it is thrown.
  const dial = rangeDial(`${key}/dial`, {
    label,
    value: bound.value,
    min: low,
    max: high,
    step: limit.step,
    decimals: limit.decimals,
    unit: unitOf(limit),
    bookmarks: limit.bookmarks.map((mark) => ({ value: mark.value, label: said(mark.label) })),
    disabled: !active,
    debounceMs: DRAG_MS,
    onCommit: (value) => set(formatDialValue(value)),
  });
  return { ...dial, children: [...(dial.children ?? []), off] };
}

/** One metric: its four numbers in a line, and its sliders while it is the open
 *  one. Only one is open, so a long list of gases stays a list. */
function limitRows(id: string, doc: DocumentIdentity, state: AirAlarmState, limit: AirAlarmLimit, active: boolean): UiNode {
  const key = `${id}/limit/${limit.metric}`;
  const open = (alarmPages.get(id) ?? state.limits?.[0]?.metric) === limit.metric;
  const shown = (index: number): string => {
    const bound = limit.bounds[index];
    return bound?.on ? formatDialValue(bound.value, limit.decimals) : S.tfs("ui.air_alarm.no_value");
  };
  return column(key, some(
    row(`${key}/head`, some(
      press(`${key}/open`, said(limit.label), () => {
        alarmPages.set(id, open ? "" : limit.metric);
        return undefined;
      }, { variant: open ? "selected" : "default" }),
      text(`${key}/summary`, S.tfs("ui.air_alarm.limits_summary", {
        hmin: shown(0), wmin: shown(1), wmax: shown(2), hmax: shown(3), unit: unitOf(limit),
      }), ["grow", "list-label"]),
      limit.changed ? text(`${key}/changed`, S.tfs("ui.air_alarm.limits_changed"), ["hint"]) : null,
      limit.changed
        ? press(`${key}/reset`, S.tfs("ui.air_alarm.limits_reset"), scriptAction(doc, "reset_threshold", limit.metric), { disabled: !active })
        : null,
    ), { cls: ["list-row"] }),
    open
      ? panel(`${key}/bounds`, limit.bounds.map((bound, index) => boundControl(
          `${key}/${BOUNDS[index]}`, doc, limit, index, bound, said(state.bound_labels?.[BOUNDS[index]!]), active,
        )), { cls: ["workspace-control-grid"] })
      : null,
  ));
}

export function airAlarmBody(id: string, doc: DocumentIdentity, state: AirAlarmState, active: boolean): UiNode[] {
  const modes: AirAlarmAction[] = [];
  const presets: AirAlarmAction[] = [];
  const alarms: AirAlarmAction[] = [];
  const typed: AirAlarmAction[] = [];
  state.actions?.forEach((action) => {
    if (action.key.startsWith("mode_")) modes.push(action);
    else if (action.key.startsWith("preset_")) presets.push(action);
    else if (action.key.startsWith("alarm_")) alarms.push(action);
    if (action.max_length !== undefined) typed.push(action);
  });
  const limits = state.limits ?? [];
  const sources = state.sources ?? [];
  return some(
    state.locked ? Notice(`${id}/alarm/locked`, S.tfs("ui.air_alarm.locked"), { tone: "idle" }) : null,
    state.online ? null : Notice(`${id}/alarm/alone`, S.tfs("ui.air_alarm.no_network"), { tone: "idle" }),
    state.program_faulted
      ? Notice(`${id}/alarm/program`, S.tfs("ui.air_alarm.program_failed"), { tone: "off" })
      : null,
    Section(`${id}/alarm/air`, S.tfs("ui.air_alarm.section.atmosphere"), some(
      LabeledList(`${id}/alarm/readings`, [
        ...(typeof state.area === "string" && state.area.length > 0
          ? [{ label: S.tfs("ui.air_alarm.label.area"), value: state.area }]
          : []),
        ...(state.readouts ?? []).map(readoutRow),
        ...(state.preset_label ? [{ label: S.tfs("ui.air_alarm.label.preset"), value: said(state.preset_label) }] : []),
        ...(state.gases ?? []).map(gasRow),
      ]),
      state.more_gases
        ? text(`${id}/alarm/more`, S.tfs("ui.air_alarm.more_gases", { count: state.more_gases }), ["hint"])
        : null,
    )),
    sources.length
      ? Section(`${id}/alarm/sources`, S.tfs("ui.air_alarm.section.sources"),
          sources.map((source, index) => sourceRow(`${id}/alarm/source/${index}`, source)))
      : null,
    modes.length
      ? Section(`${id}/alarm/mode`, S.tfs("ui.air_alarm.label.mode"),
          [choices(id, "modes", doc, modes, `mode_${state.mode}`, active && state.online)])
      : null,
    alarms.length
      ? Section(`${id}/alarm/manual`, S.tfs("ui.air_alarm.label.alert"), some(
          state.manual_alarm ? text(`${id}/alarm/manual/on`, S.tfs("ui.air_alarm.manual_on"), ["list-label"]) : null,
          choices(id, "alarms", doc, alarms, undefined, active),
        ))
      : null,
    presets.length
      ? Section(`${id}/alarm/preset`, S.tfs("ui.air_alarm.label.preset"),
          [choices(id, "presets", doc, presets, `preset_${state.preset}`, active)])
      : null,
    limits.length
      ? Section(`${id}/alarm/limits`, S.tfs("ui.air_alarm.section.limits"), [
          text(`${id}/alarm/limits/legend`, S.tfs("ui.air_alarm.limits_legend"), ["hint"]),
          ...limits.map((limit) => limitRows(id, doc, state, limit, active)),
          ...actionNodes(id, doc, typed.map((action) => ({
            key: action.key,
            label: { plain: said(action.label) },
            input_label: { plain: said(action.input_label) },
            max_length: action.max_length,
          })), active),
        ])
      : null,
  );
}
