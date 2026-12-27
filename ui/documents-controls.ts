// Reachable device cards in a Controls workspace, driven by `script.linked`.
import type { UiNode } from "@lunatic/ui";
import type { DocumentIdentity, LinkedLiveEntry, ModuleState } from "./document-model";
import { linkedPipeBody } from "./documents/pipe-panel";
import { TREE_ROOM, column, icon, nodeCount, row, some, text } from "./view";
import * as S from "./strings";

const PANEL_ID_LIMIT = 52;
/** A card that names its machine and says why its controls are not there. */
const CARD_HEADER_NODES = 10;

function addressPart(address: string, index: number): string {
  return /^[a-zA-Z0-9_:.-]{1,64}$/.test(address) && !address.includes("..")
    ? address
    : `index/${index}`;
}

function linkedCard(
  id: string,
  doc: DocumentIdentity,
  entry: LinkedLiveEntry,
  active: boolean,
  index: number,
  unique: boolean,
  room: number,
): UiNode {
  const address = addressPart(entry.address, index);
  const prefix = `${id}/controls/`;
  const key = unique && `${prefix}${address}`.length <= PANEL_ID_LIMIT ? `${prefix}${address}` : `${prefix}index/${index}`;
  const cardActive = active && entry.online;
  const sprite = icon(`${key}/sprite`, entry.sprite, entry.name, ["workspace-control-icon"]);
  const status = text(
    `${key}/status`,
    S.tfs(entry.online ? "module.link.state.online" : "ui.device.offline"),
    ["workspace-control-status", entry.online ? "tone-on" : "tone-off"],
  );
  const identity = column(`${key}/identity`, [
    text(`${key}/name`, entry.name, ["workspace-control-name"]),
    row(`${key}/address`, [
      text(`${key}/address/value`, entry.address, ["workspace-control-address"]),
      status,
    ], { cls: ["workspace-control-address-row"] }),
  ], { cls: ["workspace-control-identity"] });
  const header: UiNode[] = [
    row(`${key}/header`, some(sprite, identity), { cls: ["workspace-control-header"] }),
    ...(!cardActive ? [text(`${key}/disabled`, S.tfs("ui.document.unavailable"), ["workspace-control-disabled"])] : []),
  ];
  const controls = linkedPipeBody(key, doc, entry, cardActive);
  return column(key, [
    ...header,
    ...(nodeCount([...header, ...controls]) < room ? controls
      : [text(`${key}/no-room`, S.tfs("ui.workspace.controls_no_room"), ["workspace-control-disabled"])]),
  ], { cls: ["workspace-control-card"] });
}

/** Draw only linked child cards. The owning document renders its own rows in
 *  Details. `spent` is the nodes it has drawn: a card the tree has no room left
 *  for names its machine and says where its controls are. */
export function controlWorkspace(
  id: string,
  doc: DocumentIdentity,
  state: Partial<ModuleState>,
  active: boolean,
  spent = 0,
): UiNode[] {
  const linked = state.script?.linked;
  if (linked === undefined) return [];
  if (!linked.length)
    return [text(`${id}/controls/empty`, S.tfs("ui.workspace.controls_empty"), ["hint"])];
  // Count exact addresses once so duplicate IDs keep their ordinal fallback.
  // A single entry is necessarily unique and does not need a map allocation.
  let addressCounts: Map<string, number> | undefined;
  if (linked.length > 1) {
    addressCounts = new Map();
    for (const entry of linked) {
      const count = addressCounts.get(entry.address) ?? 0;
      addressCounts.set(entry.address, count + 1);
    }
  }
  // Every card keeps enough for its header, so the last is still named.
  let room = TREE_ROOM - spent - linked.length * CARD_HEADER_NODES;
  return [row(`${id}/controls/grid`, linked.map((entry, index) => {
    const card = linkedCard(id, doc, entry, active, index,
      linked.length === 1 || addressCounts?.get(entry.address) === 1, room + CARD_HEADER_NODES);
    room -= Math.max(0, nodeCount([card]) - CARD_HEADER_NODES);
    return card;
  }), { cls: ["workspace-control-grid"] })];
}
