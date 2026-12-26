// A native module document (`link`, `files`, `editor`), drawn section by
// section. Each heading is drawn once where its first row appears and its rows
// underneath in the order sent (docs/tgui/documents.md).
import type { ListRow, Tone, UiLabel, UiNode } from "@lunatic/ui";
import { Choice, LabeledList, Section, Stack } from "@lunatic/ui";
import type {
  DocumentIdentity,
  ModuleState,
  Readout,
  Subject,
  Toggle,
} from "./document-model";
import { readoutText, renderLabel } from "./labels";
import {
  subjectCard,
  toggleAction,
  toggleCard,
  toggleKeyLookup,
  toggleRows,
} from "./documents-choices";
import { orderedCards, type OrderedCard } from "./documents/member-order";
import { moduleScriptExtras } from "./documents/extras";
import { row, text } from "./view";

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
  const readoutsBySection = new Map<string, Readout[]>();
  const togglesBySection = new Map<string, typeof toggles>();
  const subjectHeadings: [string, UiLabel | null | undefined][] = [];
  const sectionIdentity = (section: UiLabel | null | undefined): string =>
    section == null ? "" : JSON.stringify(section);
  const see = (identity: string, section: UiLabel | null | undefined): void => {
    if (headings.has(identity)) return;
    order.push(identity);
    headings.set(identity, section);
  };
  for (const reading of readouts) {
    const section = reading.section;
    const identity = sectionIdentity(section);
    const here = readoutsBySection.get(identity);
    if (here) here.push(reading);
    else readoutsBySection.set(identity, [reading]);
    if (reading.subject) subjectHeadings.push([identity, section]);
    else see(identity, section);
  }
  const toggleKeys = toggleKeyLookup(toggles);
  for (const toggle of toggles) {
    const section = toggle.section;
    const identity = sectionIdentity(section);
    const here = togglesBySection.get(identity);
    if (here) here.push(toggle);
    else togglesBySection.set(identity, [toggle]);
    see(identity, section);
  }
  // Subject readings join their section's cards after the switches place it.
  for (const [identity, section] of subjectHeadings) see(identity, section);

  const out: UiNode[] = [];
  for (const [place, identity] of order.entries()) {
    const section = headings.get(identity);
    const key = `${id}/part/${place}`;
    const here = readoutsBySection.get(identity) ?? [];
    const togglesHere = togglesBySection.get(identity) ?? [];
    // Members the server lets the reader rearrange leave the grid for a
    // list of their own, whichever kind of row each came as.
    const order = state.orders?.find((offer) =>
      togglesHere.some((toggle) => toggle.subject && offer.items.includes(toggle.subject.address))
      || here.some((reading) => reading.subject && offer.items.includes(reading.subject.address)));
    const ordered = (address: string | undefined): boolean =>
      address !== undefined && order !== undefined && order.items.includes(address);
    // A reading about another node is a card beside its section's
    // device choices, pressable by nobody (engine `subject`); a member
    // the wire joined says so beside its state.
    const readingCard = (press: string, reading: Readout, subject: Subject): UiNode =>
      Choice(press, { ...subjectCard(subject, reading.label), disabled: true });
    const cards = here.flatMap((reading, index) => reading.subject && !ordered(reading.subject.address)
      ? [readingCard(`${key}/card/${index}`, reading, reading.subject)]
      : []);
    const rows: ListRow[] = here
      .filter((reading) => !reading.subject)
      .map((reading) => {
        const tone = toneOf(reading.tone);
        return {
          label: renderLabel(reading.label),
          value: readoutText(reading.value),
          ...(tone ? { tone } : {}),
        };
      });
    const children: UiNode[] = [];
    // The first section's leading readings form the document headline.
    const stats = place === 1 ? rows.splice(0, 4) : [];
    if (stats.length) children.push(statBlocks(`${key}/stats`, stats));
    if (rows.length) children.push(LabeledList(`${key}/readouts`, rows));
    if (order) {
      const members: OrderedCard[] = [
        ...here.flatMap((reading) => {
          const subject = reading.subject;
          if (!subject || !ordered(subject.address)) return [];
          const press = `${key}/member/${subject.address}`;
          return [{ item: subject.address, name: subject.name || subject.address, press,
            card: readingCard(press, reading, subject) }];
        }),
        ...togglesHere.flatMap((toggle) => {
          const subject = toggle.subject;
          if (!subject || !ordered(subject.address)) return [];
          const { key: press, card } = toggleCard(key, doc, toggle, active, toggleKeys);
          return [{ item: subject.address, name: subject.name || subject.address, press, card,
            action: toggleAction(doc, toggle) }];
        }),
      ];
      children.push(orderedCards(`${key}/order`, doc, order, members, active));
    }
    children.push(
      ...toggleRows(
        key,
        doc,
        togglesHere.filter((toggle) => !ordered(toggle.subject?.address)),
        active,
        toggleKeys,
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
): UiNode[] {
  const sections = moduleSections(id, doc, state, active);
  return [
    ...sections,
    ...moduleScriptExtras(id, doc, state.script, active, sections.length),
  ];
}

/** A reading drawn to be read at a distance: its word over its number. */
function statBlocks(id: string, rows: ListRow[]): UiNode {
  return row(id, rows.map((reading, index) => Stack(`${id}/${index}`, [
    text(`${id}/${index}/label`, reading.label, ["mod-eyebrow"]),
    text(`${id}/${index}/value`, reading.value, ["mod-stat-value"]),
  ], { dir: "column", gap: 7 })), { cls: ["mod-stats"] });
}
