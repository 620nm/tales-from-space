// A native module document (`link`, `files`, `editor`), drawn section by
// section. Each heading is drawn once where its first row appears and its rows
// underneath in the order sent (docs/tgui/documents.md).
import type { ListRow, Tone, UiLabel, UiNode } from "@lunatic/ui";
import { Choice, LabeledList, Section, Stack } from "@lunatic/ui";
import type {
  DocumentIdentity,
  ModuleState,
  Readout,
  Toggle,
} from "./document-model";
import { readoutText, renderLabel } from "./labels";
import { subjectCard, toggleAction, toggleCard, toggleRows } from "./documents-choices";
import { orderedCards, type OrderedCard } from "./documents/member-order";
import { moduleScriptExtras } from "./documents/extras";
import { row, text } from "./view";

const TONES: Tone[] = ["on", "off", "idle"];

/** The provider's sections, without the document identity. */
export function moduleSections(
  id: string,
  doc: DocumentIdentity,
  state: Partial<ModuleState>,
  active: boolean,
): UiNode[] {
  const extra = state.script?.data?.readouts;
  const readings = [...(state.readouts ?? []), ...(Array.isArray(extra) ? extra as Readout[] : [])];
  const all = state.toggles ?? [];
  const sections = new Map<string, UiLabel | null | undefined>();
  const sectionKey = ({ section }: Readout | Toggle) => section == null ? "" : JSON.stringify(section);
  // Cards join their section after its switches, including read-only members.
  for (const item of [...readings.filter(r => !r.subject), ...all, ...readings]) {
    sections.set(sectionKey(item), item.section);
  }

  const out: UiNode[] = [];
  let place = 0;
  for (const [name, section] of sections) {
    const key = `${id}/part/${place++}`;
    const here = readings.filter(item => sectionKey(item) === name);
    const options = all.filter(item => sectionKey(item) === name);
    const order = state.orders?.find(offer =>
      [...here, ...options].some(item => item.subject && offer.items.includes(item.subject.address)));
    const cards: UiNode[] = [];
    const rows: ListRow[] = [];
    const members: OrderedCard[] = [];
    const choices: Toggle[] = [];
    // Each addressed row belongs to either the ordered list or the grid.
    for (const [index, reading] of here.entries()) {
      const { subject, label, value, tone } = reading;
      if (!subject) {
        const color = TONES.find(t => t === tone);
        rows.push({ label: renderLabel(label), value: readoutText(value), ...(color ? { tone: color } : {}) });
        continue;
      }
      const item = subject.address;
      const listed = order?.items.includes(item);
      const press = listed ? `${key}/member/${item}` : `${key}/card/${index}`;
      const card = Choice(press, { ...subjectCard(subject, label), disabled: true });
      if (listed) members.push({ item, name: subject.name || item, press, card });
      else cards.push(card);
    }
    for (const option of options) {
      const node = option.subject;
      if (!node || !order?.items.includes(node.address)) {
        choices.push(option);
        continue;
      }
      const { key: press, card } = toggleCard(key, doc, option, active, all);
      members.push({ item: node.address, name: node.name || node.address, press, card,
        action: toggleAction(doc, option) });
    }
    const children: UiNode[] = [];
    // The first section's leading readings form the document headline.
    const stats = place === 1 ? rows.splice(0, 4) : [];
    if (stats.length) children.push(statBlocks(`${key}/stats`, stats));
    if (rows.length) children.push(LabeledList(`${key}/readouts`, rows));
    if (order) children.push(orderedCards(`${key}/order`, doc, order, members, active));
    children.push(...toggleRows(key, doc, choices, active, all, cards));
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
