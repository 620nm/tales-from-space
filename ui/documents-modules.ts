// A native module document (`link`, `files`, `editor`), drawn section by
// section. Each heading is drawn once where its first row appears and its rows
// underneath in the order sent (docs/tgui/documents.md).
import type { ListRow, Tone, UiLabel, UiNode } from "@lunatic/ui";
import { Choice, LabeledList, Section, Stack } from "@lunatic/ui";
import type {
  DocumentIdentity,
  ModuleState,
  Readout,
} from "./document-model";
import { readoutText, renderLabel, structuralLabelId } from "./labels";
import { subjectBadge, subjectCard, toggleRows } from "./documents-choices";
import { moduleScriptExtras } from "./documents/extras";
import { row, text } from "./view";
import * as S from "./strings";

const TONES: Tone[] = ["on", "off", "idle"];
const toneOf = (tone: string | null | undefined): Tone | undefined =>
  TONES.find((known) => known === tone);

/** The provider's sections, without the document identity. */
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
): UiNode[] {
  const out: UiNode[] = heading ? [
    row(`${id}/eyebrow`, [text(`${id}/eyebrow/title`, doc.title)], { cls: ["mod-eyebrow"] }),
  ] : [];
  if (heading && state.name) out.push(text(`${id}/heading`, state.name, ["mod-head"]));
  const sections = moduleSections(id, doc, state, active);
  out.push(...sections);
  out.push(...moduleScriptExtras(id, doc, state.script, active, sections.length));
  return out;
}

/** A reading drawn to be read at a distance: its word over its number. */
function statBlocks(id: string, rows: ListRow[]): UiNode {
  return row(id, rows.map((reading, index) => Stack(`${id}/${index}`, [
    text(`${id}/${index}/label`, reading.label, ["mod-eyebrow"]),
    text(`${id}/${index}/value`, reading.value, ["mod-stat-value"]),
  ], { dir: "column", gap: 7 })), { cls: ["mod-stats"] });
}
