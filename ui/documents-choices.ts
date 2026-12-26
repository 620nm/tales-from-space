// Switches and dials. A toggle with no `option` is a switch of its own
// and ends the block before it; toggles sharing a `field` and a `group`
// are one block of choices, which is how the server says "these are
// positions of one selector" (docs/tgui/documents.md).
import type { ChoiceOpts, UiLabel, UiNode } from "@lunatic/ui";
import { Choice, ChoiceGrid } from "@lunatic/ui";
import type { DocumentIdentity, Subject, Toggle } from "./document-model";
import { documentAction } from "./document-action";
import { renderLabel, structuralLabelId } from "./labels";
import { tfs } from "./strings";
import { bind, row, text } from "./view";

type Badge = NonNullable<ChoiceOpts["badge"]>;

type ToggleKeyLookup = {
  counts: Map<string, Map<string, number>>;
  positions: Map<Toggle, number>;
};

/** Columns wide enough for a device card's address and role on one line. */
const CARD_MIN = 248;

/** One representation for join choices, current members and wired readouts. */
export function subjectCard(
  node: Subject,
  label: UiLabel,
  blocked?: Badge,
): Pick<ChoiceOpts, "label" | "sprite" | "detail" | "badge"> {
  const { name, address, sprite, state, online, interface: slot } = node;
  const kind = structuralLabelId(label);
  const status = state == null ? tfs("ui.device.gone") : renderLabel(state);
  const text = kind === "link.member.hardwired" ? tfs("ui.device.wired", { state: status }) : status;
  return {
    label: slot?.name || name || renderLabel(label),
    ...(sprite ? { sprite } : {}),
    detail: slot ? (name ? `${name} · ${address}` : address)
      : kind?.startsWith("link.candidate.") ? renderLabel(label) : address,
    badge: blocked ?? (structuralLabelId(state) === "link.state.unbound"
      ? { text } : { text, tone: online ? "on" : "off" }),
  };
}

/** A row the server drew without a press to take, with its disclosed
 *  reason in an off badge. Absent on every ordinary control. */
function unavailableBadge(toggle: Toggle): Badge | undefined {
  if (!toggle.unavailable) return undefined;
  return { text: renderLabel(toggle.unavailable), tone: "off" };
}

/** Such a card also LOOKS unavailable, which its own class paints: a
 *  `disabled` row node reaches the `disabled` state of no rule, since
 *  that state is a form control's (ui/theme/kit.ts). */
function grayedCard(card: UiNode, blocked: Badge | undefined): UiNode {
  if (!blocked) return card;
  return { ...card, class: [...(card.class ?? []), "choice-unavailable"] };
}

export const toggleAction = (doc: DocumentIdentity, toggle: Toggle) =>
  documentAction(doc, "toggle", {
    field: toggle.field,
    ...(toggle.option == null ? {} : { option: toggle.option }),
  });

/** The caption row: a word, and the position it is in as a press. */
function switchRow(
  id: string,
  doc: DocumentIdentity,
  toggle: Toggle,
  active: boolean,
): UiNode {
  const word = renderLabel(toggle.on ? toggle.on_text : toggle.off_text);
  const blocked = unavailableBadge(toggle);
  return row(
    `${id}/box`,
    [
      text(`${id}/label`, renderLabel(toggle.label), ["grow", "list-label"]),
      ...(blocked ? [text(`${id}/unavailable`, blocked.text, ["hint"])] : []),
      {
        id,
        type: "button",
        text: word,
        label: word,
        class: ["btn", toggle.on ? "btn-selected" : "btn-default"],
        ...(blocked ? {} : { event: bind(id, toggleAction(doc, toggle)) }),
        ...(active && !blocked ? {} : { disabled: true }),
      },
    ],
    { cls: ["list-row"] },
  );
}

/** The node ids' uniqueness and fallback positions within one document. */
export function toggleKeyLookup(allToggles: Toggle[]): ToggleKeyLookup {
  const counts = new Map<string, Map<string, number>>();
  const positions = new Map<Toggle, number>();
  for (let index = 0; index < allToggles.length; index++) {
    const toggle = allToggles[index];
    let options = counts.get(toggle.field);
    if (!options) {
      options = new Map();
      counts.set(toggle.field, options);
    }
    const option = toggle.option ?? "switch";
    options.set(option, (options.get(option) ?? 0) + 1);
    if (!positions.has(toggle)) positions.set(toggle, index);
  }
  return { counts, positions };
}

/** The node id of `toggle`'s press, unique in its document. */
function toggleKey(id: string, toggle: Toggle, lookup: ToggleKeyLookup): string {
  const option = toggle.option ?? "switch";
  const semantic = `${id}/toggle/${toggle.field}/${option}`;
  const safe = [toggle.field, option].every((part) => /^[a-zA-Z0-9_:.-]+$/.test(part) && !part.includes(".."));
  const unique = lookup.counts.get(toggle.field)?.get(option) === 1;
  // Arbitrary values stay in the callback; node IDs reserve room for `/unavailable` (+12B).
  return safe && unique && semantic.length <= 116
    ? semantic
    : `${id}/toggle-index/${lookup.positions.get(toggle) ?? -1}`;
}

/** One position of a selector, or one device card. */
export function toggleCard(id: string, doc: DocumentIdentity, toggle: Toggle, active: boolean,
  lookup: ToggleKeyLookup, key = toggleKey(id, toggle, lookup)): { key: string; card: UiNode } {
  const blocked = unavailableBadge(toggle);
  return { key, card: grayedCard(
    Choice(key, {
      label: renderLabel(toggle.label),
      ...(toggle.icon ? { sprite: toggle.icon } : {}),
      ...(toggle.color ? { color: toggle.color } : {}),
      ...(toggle.subject
        ? subjectCard(toggle.subject, toggle.label, blocked)
        : blocked ? { detail: blocked.text } : {}),
      selected: toggle.on,
      ...(blocked ? {} : { event: bind(key, toggleAction(doc, toggle)) }),
      disabled: !active || blocked != null,
    }),
    blocked,
  ) };
}

/**
 * Every toggle of one section, in the order the server sent them. The
 * field and the group together are what make two blocks two blocks, so
 * two proxied devices' rosters never merge into one. `cards` (readouts
 * about other nodes) lead the section's first block of device cards.
 */
export function toggleRows(
  id: string,
  doc: DocumentIdentity,
  toggles: Toggle[],
  active: boolean,
  lookup: ToggleKeyLookup,
  cards: UiNode[],
): UiNode[] {
  const out: UiNode[] = [];
  // One slot-ordered group per visible host. Missing sockets leave holes.
  const slots = new Map<string, Toggle[]>();
  const socket = (row: Toggle) => row.field === "link_join" && row.subject?.interface;
  for (const item of toggles) {
    const slot = socket(item);
    if (!slot) continue;
    const group = slots.get(slot.group) ?? [];
    group[slot.index] = item;
    slots.set(slot.group, group);
  }
  let pending = cards;
  let open: { key: string; choices: UiNode[] } | null = null;
  const card = (item: Toggle, key = toggleKey(id, item, lookup)) =>
    toggleCard(id, doc, item, active, lookup, key).card;
  for (const toggle of toggles) {
    const key = toggleKey(id, toggle, lookup);
    const slot = socket(toggle);
    if (slot) {
      const group = slots.get(slot.group);
      if (!group) continue;
      slots.delete(slot.group);
      open = null;
      const device = toggle.subject!.name || renderLabel(toggle.label);
      out.push(
        text(`${key}/group`, tfs("ui.module.link.choose_network_card", { device }), ["section-title"]),
        ChoiceGrid(`${key}/grid`, group.filter(Boolean).map((item) => card(item)), { min: CARD_MIN }),
      );
      continue;
    }
    if (toggle.option == null) {
      open = null;
      out.push(switchRow(key, doc, toggle, active));
      continue;
    }
    const group = toggle.group ?? "";
    const blockKey = `${toggle.field} ${group}`;
    if (!open || open.key !== blockKey) {
      if (group) out.push(text(`${key}/group`, group, ["section-title"]));
      open = { key: blockKey, choices: toggle.subject ? pending : [] };
      if (toggle.subject) pending = [];
      out.push(ChoiceGrid(`${key}/grid`, open.choices, toggle.subject ? { min: CARD_MIN } : {}));
    }
    open.choices.push(card(toggle, key));
  }
  if (pending.length) out.unshift(ChoiceGrid(`${id}/cards`, pending, { min: CARD_MIN }));
  return out;
}
