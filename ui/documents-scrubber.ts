// The scrubber's window (content/lib/scrubber_panel.luau) for the air
// scrubber and the sump pump, drawn from the properties the engine streams
// beside the view: the switch, the run behind it with its gauge, the room
// before it, supply and fault, the reach, the roster and the dials. Every
// bound is the live machine's; the server judges what it is sent.
import type { ListRow, UiNode } from "@lunatic/ui";
import { Gauge, LabeledList, Section, Stack } from "@lunatic/ui";
import type { DocumentIdentity, LiveProperty, ScrubberState } from "./document-model";
import { documentAction, scriptAction } from "./document-action";
import { entry, press, row, text } from "./view";
import * as S from "./strings";

type Live = Record<string, LiveProperty>;
type NumberRow = Extract<LiveProperty, { kind: "number" }>;

// A switch is declared with no input (limit 0) and the engine drops an act
// carrying one, so its press sends `{}`; every other act sends its value.
// The reach factors by the word the window names them with.
const REACH: Record<string, string> = { "1": "ui.scrubber.reach_tile", "5": "ui.scrubber.reach_cardinals", "9": "ui.scrubber.reach_ring" };

const reading = (live: Live, key: string): number | string | boolean | null | undefined => {
  const row = live[key];
  return row?.kind === "reading" ? row.value : undefined;
};
const switched = (live: Live, key: string): boolean | undefined => {
  const row = live[key];
  return row?.kind === "bool" ? row.value : undefined;
};
const kpa = (value: number, places: number): string => S.tfs("ui.scrubber.kpa", { value: value.toFixed(places) });

/** The run, the room, the supply and the fault, as the native rows read. */
function readings(live: Live): ListRow[] {
  const rows: ListRow[] = [];
  const line = reading(live, "line_kpa");
  const limit = reading(live, "line_limit_kpa");
  const full = typeof line === "number" && typeof limit === "number" && line >= limit;
  rows.push({
    label: S.tfs("ui.scrubber.waste"),
    value: typeof line !== "number" ? S.tfs("ui.scrubber.line_none")
      : full ? S.tfs("ui.scrubber.line_full", { pressure: kpa(line, 0) }) : kpa(line, 0),
  });
  const room = reading(live, "tile_kpa");
  rows.push({ label: S.tfs("ui.scrubber.room"), value: typeof room === "number" ? kpa(room, 1) : S.tfs("ui.scrubber.sealed") });
  const powered = reading(live, "powered");
  if (typeof powered === "boolean")
    rows.push({ label: S.tfs("ui.scrubber.supply"), value: S.tfs(powered ? "ui.scrubber.fed" : "ui.scrubber.dead") });
  const blocked = reading(live, "blocked");
  if (blocked === "fill" || blocked === "pressure")
    rows.push({ label: S.tfs("ui.scrubber.blocked"), value: S.tfs(`ui.scrubber.blocked_${blocked}`) });
  return rows;
}

/** The run's fill against the pressure at which the fan gives up. */
function gauge(id: string, live: Live): UiNode[] {
  const line = reading(live, "line_kpa");
  const limit = reading(live, "line_limit_kpa");
  if (typeof line !== "number" || typeof limit !== "number" || limit <= 0) return [];
  const share = Math.max(0, Math.min(1, line / limit));
  return [Gauge(`${id}/line/gauge`, share, { tone: share >= 1 ? "off" : share >= 0.8 ? "idle" : "on" })];
}

function dial(id: string, doc: DocumentIdentity, key: string, label: string, unit: string, dial: NumberRow, active: boolean): UiNode {
  const max = typeof dial.max === "number" ? dial.max : undefined;
  const step = dial.step ?? 1;
  const places = dial.decimals ?? 0;
  const clamp = (to: number): number => Math.max(dial.min, max !== undefined ? Math.min(max, to) : to);
  const rangeLabel = max !== undefined
    ? S.range(dial.min.toFixed(places), max.toFixed(places), unit)
    : S.rangeFrom(dial.min.toFixed(places), unit);
  // A step stays on the dial; a typed number goes as typed and the server
  // refuses one off it.
  const send = (to: number) => scriptAction(doc, key, to.toFixed(places));
  return Stack(`${id}/${key}`, [
    row(`${id}/${key}/head`, [
      text(`${id}/${key}/label`, label, ["grow", "list-label"]),
      text(`${id}/${key}/range`, rangeLabel, ["hint"]),
    ], { cls: ["list-row"] }),
    Stack(`${id}/${key}/controls`, [
      press(`${id}/${key}/down`, S.LOWER, send(clamp(dial.value - step)), { disabled: !active || dial.value <= dial.min }),
      entry(`${id}/${key}/value`, dial.value.toFixed(places), (typed) => {
        const wanted = Number(typed);
        return Number.isFinite(wanted) ? send(wanted) : undefined;
      }, { cls: ["num"], disabled: !active, label }),
      press(`${id}/${key}/up`, S.RAISE, send(clamp(dial.value + step)), {
        disabled: !active || (max !== undefined && dial.value >= max),
      }),
    ], { align: "center", gap: 4 }),
  ], { dir: "column", gap: 4, cls: ["card"] });
}

function reach(id: string, doc: DocumentIdentity, live: Live, active: boolean): UiNode[] {
  const service = live.service;
  if (service?.kind !== "choice") return [];
  return [row(`${id}/service`, service.options.map((factor) => press(
    `${id}/service/${factor}`,
    S.tfs(REACH[factor] ?? "ui.scrubber.reach_factor", { factor: `${factor}×` }),
    scriptAction(doc, "service", factor),
    { variant: service.value === factor ? "selected" : "ghost", disabled: !active || service.value === factor },
  )), { gap: 4 })];
}

function roster(id: string, doc: DocumentIdentity, live: Live, liquid: boolean, active: boolean): UiNode[] {
  const filter = live.filter;
  const all = switched(live, "whole_air");
  const words = liquid
    ? { heading: "ui.scrubber.liquid", all: "ui.scrubber.liquid_all", some: "ui.scrubber.liquid_selected" }
    : { heading: "ui.scrubber.roster", all: "ui.scrubber.roster_all", some: "ui.scrubber.roster_selected" };
  const nodes: UiNode[] = [];
  if (all !== undefined)
    nodes.push(row(`${id}/whole_air`, [
      text(`${id}/whole_air/label`, S.tfs(words.heading), ["grow", "list-label"]),
      press(`${id}/whole_air/toggle`, S.tfs(all ? words.all : words.some), documentAction(doc, "whole_air", {}), {
        variant: all ? "selected" : "ghost", disabled: !active,
      }),
    ], { cls: ["list-row"] }));
  if (filter?.kind === "key_set") {
    // One run of buttons under each heading, in the pack's own order.
    let run: UiNode[] = [];
    let heading: string | null | undefined = undefined;
    const flush = () => {
      if (run.length) nodes.push(row(`${id}/filter/run/${nodes.length}`, run, { gap: 4 }));
      run = [];
    };
    filter.options.forEach((key, index) => {
      const group = filter.groups[index] ?? null;
      if (group !== heading) {
        flush();
        heading = group;
        if (group) nodes.push(text(`${id}/filter/heading/${index}`, group, ["list-label"]));
      }
      run.push(press(`${id}/filter/${index}`, filter.names[index] ?? key, scriptAction(doc, "filter", key), {
        variant: filter.value.includes(key) ? "selected" : "ghost", disabled: !active,
      }));
    });
    flush();
  }
  return nodes;
}

export function scrubberBody(id: string, doc: DocumentIdentity, state: ScrubberState, live: Live | undefined, active: boolean): UiNode[] {
  if (!live) return [text(`${id}/unavailable`, S.tfs("ui.document.unavailable"), ["notice"])];
  const liquid = state.liquid === true;
  const controller = reading(live, "controller");
  // A machine an air alarm drives reads here and is set there.
  const settable = active && typeof controller !== "string";
  const on = switched(live, "on") === true;
  const rate = live.rate_lps;
  const floor = live.floor_kpa;
  return [
    ...(typeof controller === "string"
      ? [text(`${id}/controlled`, S.tfs("ui.scrubber.controlled_from", { address: controller }), ["notice"])]
      : []),
    Section(`${id}/machine`, S.tfs("ui.scrubber.power"), [
      row(`${id}/power`, [
        text(`${id}/power/state`, S.tfs(on ? "ui.scrubber.on" : "ui.scrubber.off"), ["grow", "list-label"]),
        press(`${id}/power/toggle`, S.tfs(on ? "ui.scrubber.turn_off" : "ui.scrubber.turn_on"), documentAction(doc, "on", {}), {
          variant: on ? "selected" : "primary", disabled: !settable,
        }),
      ], { cls: ["list-row"] }),
      ...gauge(id, live),
      LabeledList(`${id}/readings`, readings(live)),
    ]),
    Section(`${id}/reach`, S.tfs("ui.scrubber.reach"), reach(id, doc, live, settable)),
    Section(`${id}/roster`, S.tfs(liquid ? "ui.scrubber.liquid" : "ui.scrubber.roster"), roster(id, doc, live, liquid, settable)),
    ...(rate?.kind === "number" ? [dial(id, doc, "rate_lps", S.tfs("ui.scrubber.rate"), S.tfs("ui.scrubber.unit_lps"), rate, settable)] : []),
    ...(floor?.kind === "number" ? [dial(id, doc, "floor_kpa", S.tfs("ui.scrubber.stop_at"), S.tfs("ui.scrubber.unit_kpa"), floor, settable)] : []),
  ];
}
