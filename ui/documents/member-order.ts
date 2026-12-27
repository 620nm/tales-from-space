// A list the server says may be rearranged (engine `orders`): one card a
// line, dragged to a line's upper or lower edge or stepped with its arrows.
// Every move names two items, so the server lands it on the list it holds.
import type { UiEvent, UiNode } from "@lunatic/ui";
import { IconButton, Stack } from "@lunatic/ui";
import { documentAction } from "../document-action";
import type { DocumentIdentity, OrderOffer } from "../document-model";
import * as S from "../strings";
import { bind, bindsMainHud, type Command, type Handler } from "../view";

/** One item's card: its name, its drawn `Choice`, and what a press on it does. */
export interface OrderedCard {
  item: string;
  name: string;
  /** The card's press, which covers it (`Choice`). */
  press: string;
  card: UiNode;
  /** Absent on a card that is only listed. */
  action?: Handler;
}

const move = (doc: DocumentIdentity, order: OrderOffer, item: string, before?: string): Command =>
  documentAction(doc, "reorder", { field: order.field, item, ...(before === undefined ? {} : { before }) });

/** The item `item` goes before when it lands just after `target`. */
function after(order: OrderOffer, item: string, target: string): string | undefined {
  const rest = order.items.filter((held) => held !== item);
  return rest[rest.indexOf(target) + 1];
}

function dropped(doc: DocumentIdentity, order: OrderOffer, cards: OrderedCard[],
  target: string, event: UiEvent): Command | undefined {
  const item = cards.find((card) => card.press === event.drop?.source)?.item;
  if (item === undefined || item === target) return undefined;
  return move(doc, order, item, event.drop?.before ? target : after(order, item, target));
}

/** `cards` in the server's order, each with its place controls. */
export function orderedCards(
  id: string,
  doc: DocumentIdentity,
  order: OrderOffer,
  cards: OrderedCard[],
  active: boolean,
): UiNode {
  const lines: OrderedCard[] = [];
  let firstPositionByItem: Map<string, number> | undefined;
  if (order.items.length > 0 && cards.length > 0) {
    const cardsByItem = new Map<string, OrderedCard[]>();
    for (const card of cards) {
      let matching = cardsByItem.get(card.item);
      if (!matching) {
        matching = [];
        cardsByItem.set(card.item, matching);
      }
      matching.push(card);
    }
    firstPositionByItem = new Map();
    for (let index = 0; index < order.items.length; index++) {
      const item = order.items[index];
      if (!firstPositionByItem.has(item)) firstPositionByItem.set(item, index);
      const matching = cardsByItem.get(item);
      if (matching) for (const card of matching) lines.push(card);
    }
  }
  const endpoint = {
    group: `${doc.id}:${order.field}`,
    binding: { document: doc.id, generation: doc.generation },
    insert: true,
  };
  return Stack(id, lines.map((line) => {
    const at = firstPositionByItem?.get(line.item) ?? 0;
    const step = (word: "up" | "down", glyph: string, to: number): UiNode => {
      const key = `${line.press}/${word}`;
      const before = order.items[word === "up" ? to : to + 1];
      return IconButton(key, glyph, S.tfs(`ui.device.move_${word}`, { name: line.name }), {
        event: bind(key, move(doc, order, line.item, before)),
        disabled: !active || to < 0 || to >= order.items.length,
      });
    };
    const event = bind(line.press, (e: UiEvent) => {
      if (e.type === "drop") return dropped(doc, order, cards, line.item, e);
      return typeof line.action === "function" ? line.action(e) : line.action;
    });
    const pressed = (node: UiNode): UiNode => node.id !== line.press ? node : {
      ...node,
      event,
      ...(active ? { disabled: false } : {}),
      // A remote view's documents are not this package's to bind.
      ...(active && bindsMainHud() ? { dragSource: endpoint, dropTarget: endpoint } : {}),
    };
    return Stack(`${line.press}/line`, [
      { ...line.card, class: [...(line.card.class ?? []), "grow"], children: line.card.children?.map(pressed) },
      step("up", "\u2191", at - 1),
      step("down", "\u2193", at + 1),
    ], { dir: "row", gap: 4, align: "center" });
  }), { dir: "column", gap: 4 });
}
