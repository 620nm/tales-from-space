// Reachable device cards in a Controls workspace, driven by `script.linked`.
import type { UiNode } from "@lunatic/ui";
import type { DocumentIdentity, LinkedLiveEntry, ModuleState } from "./document-model";
import { linkedPipeBody } from "./documents/pipe-panel";
import { column, icon, row, some, text } from "./view";
import * as S from "./strings";

const PANEL_ID_LIMIT = 52;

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
  const children: UiNode[] = [
    row(`${key}/header`, some(sprite, identity), { cls: ["workspace-control-header"] }),
    ...(!cardActive ? [text(`${key}/disabled`, S.tfs("ui.document.unavailable"), ["workspace-control-disabled"])] : []),
    ...linkedPipeBody(key, doc, entry, cardActive),
  ];
  return column(key, children, { cls: ["workspace-control-card"] });
}

/** Draw only linked child cards. The owning document renders its own rows in Details. */
export function controlWorkspace(
  id: string,
  doc: DocumentIdentity,
  state: Partial<ModuleState>,
  active: boolean,
): UiNode[] {
  const linked = state.script?.linked;
  if (linked === undefined) return [];
  if (!linked.length)
    return [text(`${id}/controls/empty`, S.tfs("ui.workspace.controls_empty"), ["hint"])];
  return [row(`${id}/controls/grid`, linked.map((entry, index) => linkedCard(
    id, doc, entry, active, index,
    linked.filter((other) => other.address === entry.address).length === 1,
  )), { cls: ["workspace-control-grid"] })];
}
