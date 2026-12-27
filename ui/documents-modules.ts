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
  const offers = state.orders;
  let hasSubjects = false;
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
    if (reading.subject) {
      subjectHeadings.push([identity, section]);
      hasSubjects = true;
    } else see(identity, section);
  }
  const toggleKeys = toggleKeyLookup(toggles);
  for (const toggle of toggles) {
    const section = toggle.section;
    const identity = sectionIdentity(section);
    const here = togglesBySection.get(identity);
    if (here) here.push(toggle);
    else togglesBySection.set(identity, [toggle]);
    if (toggle.subject) hasSubjects = true;
    see(identity, section);
  }
  // Subject readings join their section's cards after the switches place it.
  for (const [identity, section] of subjectHeadings) see(identity, section);

  // An address belongs to the earliest offer that names it. Each section
  // chooses the earliest such offer among its subjects, matching `find`.
  let firstOfferByAddress: Map<string, number> | undefined;
  if (offers && offers.length > 0 && hasSubjects) {
    for (let index = 0; index < offers.length; index++) {
      const items = offers[index].items;
      if (items.length === 0) continue;
      if (!firstOfferByAddress) firstOfferByAddress = new Map();
      for (const address of items) {
        if (!firstOfferByAddress.has(address)) firstOfferByAddress.set(address, index);
      }
    }
  }

  const out: UiNode[] = [];
  for (const [place, identity] of order.entries()) {
    const section = headings.get(identity);
    const key = `${id}/part/${place}`;
    const here = readoutsBySection.get(identity) ?? [];
    const togglesHere = togglesBySection.get(identity) ?? [];
    // Members the server lets the reader rearrange leave the grid for a
    // list of their own, whichever kind of row each came as.
    let orderIndex: number | undefined;
    if (firstOfferByAddress) {
      for (const reading of here) {
        const address = reading.subject?.address;
        const candidate = address === undefined ? undefined : firstOfferByAddress.get(address);
        if (candidate !== undefined && (orderIndex === undefined || candidate < orderIndex))
          orderIndex = candidate;
      }
      for (const toggle of togglesHere) {
        const address = toggle.subject?.address;
        const candidate = address === undefined ? undefined : firstOfferByAddress.get(address);
        if (candidate !== undefined && (orderIndex === undefined || candidate < orderIndex))
          orderIndex = candidate;
      }
    }
    const offer = orderIndex === undefined || offers === undefined ? undefined : offers[orderIndex];
    const ordered = (address: string | undefined): boolean =>
      address !== undefined && orderIndex !== undefined && firstOfferByAddress?.get(address) === orderIndex;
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
    const stats = place === 0 ? rows.splice(0, 4) : [];
    if (stats.length) children.push(statBlocks(`${key}/stats`, stats));
    if (rows.length) children.push(LabeledList(`${key}/readouts`, rows));
    if (offer) {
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
      children.push(orderedCards(`${key}/order`, doc, offer, members, active));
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
