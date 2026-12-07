// A module document, drawn section by section. Each heading is drawn
// once where its first row appears and its rows underneath in the order
// they were sent, so the SERVER's row order is the layout and the
// document grows no nesting level (docs/tgui/documents.md).
import type { ListRow, Tone, UiLabel, UiNode } from "@lunatic/ui";
import { Choice, Gauge, LabeledList, Section, Stack } from "@lunatic/ui";
import type {
  DocumentIdentity,
  LabelRow,
  ModuleState,
  Readout,
  Setpoint,
} from "./document-model";
import { documentAction } from "./document-action";
import { readoutText, renderLabel, structuralLabelId } from "./labels";
import { matterBlock } from "./matter-block";
import { subjectBadge, subjectCard, toggleRows } from "./documents-choices";
import { moduleScriptExtras } from "./documents/extras";
import { column, entry, press, row, some, text } from "./view";
import * as S from "./strings";

// A value longer than the row's cap is refused outright by
// `Sim::ui_act`, and no node in the vocabulary carries a length limit,
// so an over-long entry is cut here rather than pressed into silence.
const capped = (value: string, max: number | undefined): string =>
  max === undefined ? value : [...value].slice(0, Math.max(0, max)).join("");

const TONES: Tone[] = ["on", "off", "idle"];
const toneOf = (tone: string | null | undefined): Tone | undefined =>
  TONES.find((known) => known === tone);

/** A label on the left and one thing on the right, in the order sent. */
export function moduleLabelRow(
  id: string,
  doc: DocumentIdentity,
  entryRow: LabelRow,
  active: boolean,
): UiNode {
  const rowLabel = renderLabel(entryRow.label);
  const caption = text(`${id}/label`, rowLabel, [
    "grow",
    "list-label",
  ]);
  if (entryRow.row === "press") {
    const pressCaption = renderLabel(entryRow.text);
    return row(
      id,
      [
        caption,
        press(
          `${id}/press`,
          pressCaption,
          documentAction(doc, "toggle", {
            field: entryRow.field,
            ...(entryRow.option == null ? {} : { option: entryRow.option }),
          }),
          { disabled: !active || !entryRow.enabled, label: pressCaption, cls: ["mod-pill"] },
        ),
      ],
      { cls: ["module-row"] },
    );
  }
  if (entryRow.row === "input") {
    const box = `${id}/value`;
    const submitCaption = entryRow.text ? renderLabel(entryRow.text) : S.SET;
    return row(
      id,
      [
        caption,
        entry(box, "", () => undefined, { submitOnly: true, disabled: !active, label: rowLabel }),
        press(
          `${id}/send`,
          submitCaption,
          (e) =>
            documentAction(doc, "action", {
              action: entryRow.action,
              value: capped(e.value ?? "", entryRow.max_length),
            }),
          {
            submit: box,
            variant: "primary",
            disabled: !active,
            ...(entryRow.text ? { label: submitCaption } : {}),
          },
        ),
      ],
      { cls: ["list-row"] },
    );
  }
  return row(
    id,
    [caption, text(`${id}/word`, renderLabel(entryRow.text), ["list-value"])],
    { cls: ["list-row"] },
  );
}

/** A setpoint as a player reads it: `shown` scales the stored value and
 * names its unit; every act still carries stored units. */
export interface SetpointDisplay {
  spell: (stored: number) => string;
  unit: string;
  stored: (typed: number) => number;
  /** The bounds as text, one-sided where the row has one bound, null with none. */
  range: string | null;
}
export function setpointDisplay(point: Setpoint): SetpointDisplay {
  const places = point.decimals ?? 0;
  const shown = point.shown;
  const scale = shown && Number.isFinite(shown.scale) && shown.scale > 0 ? shown.scale : 1;
  const unit = shown ? shown.unit : point.unit;
  const spell = (stored: number): string => (stored * scale).toFixed(places);
  const bound = (value: number | undefined): string | null =>
    typeof value === "number" && Number.isFinite(value) ? spell(value) : null;
  const min = bound(point.min);
  const max = bound(point.max);
  const range = min !== null && max !== null ? S.range(min, max, unit)
    : min !== null ? S.rangeFrom(min, unit)
    : max !== null ? S.rangeTo(max, unit)
    : null;
  return { spell, unit, stored: (typed) => typed / scale, range };
}

/**
 * A dial with its range under it. Nothing here does the arithmetic the
 * server owns: a step press sends the STEP it wants and the end stops
 * send `min`/`max`, and the server's `NumberSpec::resolve` decides what that comes to
 * (docs/tgui/action-boundary.md).
 */
export function moduleSetpointRow(
  id: string,
  doc: DocumentIdentity,
  point: Setpoint,
  active: boolean,
): UiNode {
  const { spell, unit, stored, range } = setpointDisplay(point);
  const label = renderLabel(point.label);
  const step = point.step && point.step > 0 ? point.step : 1;
  const move = (to: number) =>
    documentAction(doc, "set", { field: point.field, value: stored(to) });
  const stepBy = (by: number) =>
    documentAction(doc, "set", { field: point.field, adjust: by });
  const box = `${id}/value`;
  return column(
    id,
    [
      row(
        `${id}/head`,
        some(
          text(`${id}/label`, label, ["grow", "list-label"]),
          range === null ? null : text(`${id}/range`, range, ["hint"]),
        ),
        { cls: ["list-row"] },
      ),
      Stack(
        `${id}/controls`,
        some(
          press(`${id}/down`, S.LOWER, stepBy(-step), {
            disabled: !active,
          }),
          entry(
            box,
            spell(point.value),
            (value) => {
              const wanted = Number(value);
              return Number.isFinite(wanted) ? move(wanted) : undefined;
            },
            { cls: ["num"], disabled: !active, label },
          ),
          unit ? text(`${id}/unit`, unit, ["mod-unit"]) : null,
          press(`${id}/up`, S.RAISE, stepBy(step), {
            disabled: !active,
          }),
        ),
        { align: "center", gap: 4 },
      ),
    ],
    { cls: ["card"] },
  );
}

/** The provider's sections, without the document identity or footer. This is
 * shared by the normal module body and each nested control card, so local
 * section labels and row order keep one renderer. */
export function moduleSections(
  id: string,
  doc: DocumentIdentity,
  state: Partial<ModuleState>,
  active: boolean,
): UiNode[] {
  const scriptReadouts = Array.isArray(state.script?.data?.readouts)
    ? (state.script!.data!.readouts as Readout[])
    : [];
  const readouts = [...(state.readouts ?? []), ...scriptReadouts];
  const toggles = state.toggles ?? [];
  const labels = state.labels ?? [];
  const setpoints = state.setpoints ?? [];
  const blocks = state.matter ?? [];
  const order: string[] = [];
  const headings = new Map<string, UiLabel | null | undefined>();
  const sectionIdentity = (section: UiLabel | null | undefined): string =>
    section == null ? "" : JSON.stringify(section);
  const see = (section: UiLabel | null | undefined): void => {
    const identity = sectionIdentity(section);
    if (headings.has(identity)) return;
    order.push(identity);
    headings.set(identity, section);
  };
  // A reading about another node joins its section's cards, so it
  // places that section no earlier than the switches do.
  for (const reading of readouts) if (!reading.subject) see(reading.section);
  for (const toggle of toggles) see(toggle.section);
  for (const reading of readouts) if (reading.subject) see(reading.section);
  for (const entryRow of labels) see(entryRow.section);
  for (const point of setpoints) see(point.section);
  for (const block of blocks) see(block.section);

  const out: UiNode[] = [];
  for (const [place, identity] of order.entries()) {
    const section = headings.get(identity);
    const key = `${id}/part/${place}`;
    const here = readouts.filter((reading) => sectionIdentity(reading.section) === identity);
    // A reading about another node is a card beside its section's
    // device choices, pressable by nobody (engine `subject`); a member
    // the wire joined says so beside its state.
    const cards = here.flatMap((reading, index) => reading.subject
      ? [Choice(`${key}/card/${index}`, { ...subjectCard(reading.subject, reading.label, undefined,
        structuralLabelId(reading.label) === "link.member.hardwired"
          ? { ...subjectBadge(reading.subject), text: S.tfs("ui.device.wired", { state: subjectBadge(reading.subject).text }) }
          : undefined), disabled: true })]
      : []);
    const rows: ListRow[] = here
      .filter((reading) => !reading.subject)
      .map((reading) => ({
        label: renderLabel(reading.label),
        value: readoutText(reading.value),
        ...(toneOf(reading.tone) ? { tone: toneOf(reading.tone)! } : {}),
      }));
    const children: UiNode[] = [];
    // The first section's leading readings are the document's headline;
    // everything after it stays a labeled list.
    const stats = place === 0 ? rows.slice(0, 4) : [];
    if (stats.length) children.push(statBlocks(`${key}/stats`, stats));
    if (rows.length > stats.length)
      children.push(LabeledList(`${key}/readouts`, rows.slice(stats.length)));
    children.push(
      ...toggleRows(
        key,
        doc,
        toggles.filter((toggle) => sectionIdentity(toggle.section) === identity),
        active,
        toggles,
        cards,
      ),
    );
    for (const [index, entryRow] of labels.entries())
      if (sectionIdentity(entryRow.section) === identity)
        children.push(moduleLabelRow(`${id}/label/${entryRow.row === "input" ? entryRow.action : index}`, doc, entryRow, active));
    for (const point of setpoints)
      if (sectionIdentity(point.section) === identity)
        children.push(moduleSetpointRow(`${id}/set/${point.field}`, doc, point, active));
    for (const [index, block] of blocks.entries())
      if (sectionIdentity(block.section) === identity)
        children.push(matterBlock(`${id}/matter/${index}`, block));
    if (!children.length) continue;
    out.push(
      section != null
        ? Section(key, renderLabel(section), children)
        : Stack(key, children, { dir: "column", gap: 4 }),
    );
  }
  return out;
}

/** Every generic row of a module document, grouped under its headings. */
export function moduleBody(
  id: string,
  doc: DocumentIdentity,
  state: Partial<ModuleState>,
  active: boolean,
  heading = true,
  footer = true,
): UiNode[] {
  const out: UiNode[] = heading ? [
    row(`${id}/eyebrow`, [text(`${id}/eyebrow/title`, doc.title)], { cls: ["mod-eyebrow"] }),
  ] : [];
  if (heading && state.name) out.push(text(`${id}/heading`, state.name, ["mod-head"]));
  if (state.gauge !== null && state.gauge !== undefined)
    out.push(Gauge(`${id}/gauge`, state.gauge));
  const sections = moduleSections(id, doc, state, active);
  out.push(...sections);
  out.push(...moduleScriptExtras(id, doc, state.script, active, sections.length));
  if (footer && state.notice)
    out.push(row(`${id}/foot`, [text(`${id}/foot/word`, renderLabel(state.notice))], {
      cls: ["mod-foot"],
    }));
  return out;
}

/** A reading drawn to be read at a distance: its word over its number. */
function statBlocks(id: string, rows: ListRow[]): UiNode {
  return row(id, rows.map((reading, index) => Stack(`${id}/${index}`, [
    text(`${id}/${index}/label`, reading.label, ["mod-eyebrow"]),
    text(`${id}/${index}/value`, reading.value, ["mod-stat-value"]),
  ], { dir: "column", gap: 7 })), { cls: ["mod-stats"] });
}
