// Unified Networking page widget shared by embedded-system consoles, remote
// apps, and the laptop desktop workspace: current link status, auto-discover
// toggle, available access points, and optional connected clients.
import type { UiNode } from "@lunatic/ui";
import { Section } from "@lunatic/ui";
import type { DeviceNetworkView, DocumentIdentity, NetworkHubRow } from "../document-model";
import { documentAction, scriptAction } from "../document-action";
import { column, press, row, some, text } from "../view";
import * as S from "../strings";

export interface NetworkPanelOptions {
  clients?: UiNode | null;
}

function networkStateLabel(state: string | undefined, online: boolean): string {
  switch (state) {
    case "online":
      return S.tfs("ui.network.state_online");
    case "unbound":
      return S.tfs("ui.network.state_unbound");
    case "unpowered":
      return S.tfs("ui.network.state_unpowered");
    case "out_of_range":
      return S.tfs("ui.network.state_out_of_range");
    case "parent_offline":
      return S.tfs("ui.network.state_parent_offline");
    default:
      return online ? S.tfs("ui.network.state_online") : S.tfs("ui.network.state_offline");
  }
}

function hubBadge(hub: NetworkHubRow): { text: string; tone: "tone-on" | "tone-off" } | null {
  if (!hub.online) {
    return { text: S.tfs("ui.network.hub_offline"), tone: "tone-off" };
  }
  if (hub.connected) {
    return { text: S.tfs("ui.network.connected_badge"), tone: "tone-on" };
  }
  if (hub.refusal === "access_denied") {
    return { text: S.tfs("ui.network.refusal_access_denied"), tone: "tone-off" };
  }
  if (hub.refusal === "locked" || (hub.locked && !hub.available)) {
    return { text: S.tfs("ui.network.refusal_locked"), tone: "tone-off" };
  }
  if (hub.refusal === "full") {
    return { text: S.tfs("ui.network.refusal_full"), tone: "tone-off" };
  }
  if (hub.refusal) {
    return { text: S.tfs("ui.network.refusal_unavailable"), tone: "tone-off" };
  }
  return null;
}

function currentSection(
  id: string,
  doc: DocumentIdentity,
  network: DeviceNetworkView | undefined,
  active: boolean,
): UiNode {
  const isOnline = network?.online === true || network?.state === "online";
  const hardwired = network?.hardwired === true;
  const canManage = active && network !== undefined && network.can_manage !== false && !hardwired;
  const ownMac = typeof network?.mac === "string" && network.mac.length > 0 ? network.mac : "";
  const parentMac = typeof network?.parent_mac === "string" && network.parent_mac.length > 0
    ? network.parent_mac
    : "";
  const parentName = typeof network?.parent_name === "string" && network.parent_name.length > 0
    ? network.parent_name
    : "";
  const autoOn = network?.auto_discover === true;

  const statusRow = row(`${id}/network/status`, [
    text(`${id}/network/status/label`, S.tfs("ui.network.status"), ["grow", "list-label"]),
    text(
      `${id}/network/status/value`,
      networkStateLabel(network?.state, isOnline),
      ["list-value", isOnline ? "tone-on" : "tone-off"],
    ),
  ], { cls: ["list-row"] });

  const macRow = ownMac
    ? row(`${id}/network/mac`, [
        text(`${id}/network/mac/label`, S.tfs("ui.network.address"), ["grow", "list-label"]),
        text(`${id}/network/mac/value`, ownMac, ["hint", "mono"]),
      ], { cls: ["list-row"] })
    : null;

  const parentLabel = parentName && parentName !== parentMac
    ? `${parentName} [${parentMac}]`
    : (parentName || parentMac);
  const parentRow = row(`${id}/network/parent`, some(
    column(`${id}/network/parent/info`, [
      text(`${id}/network/parent/label`, S.tfs("ui.network.parent"), ["hint"]),
      parentMac
        ? text(`${id}/network/parent/value`, parentLabel, ["list-value"])
        : text(`${id}/network/parent/empty`, S.tfs("ui.network.not_connected"), ["hint"]),
    ], { cls: ["grow"] }),
    hardwired
      ? text(`${id}/network/hardwired`, S.tfs("ui.network.hardwired"), ["hint"])
      : parentMac
        ? press(
            `${id}/network/disconnect`,
            S.tfs("ui.network.disconnect"),
            documentAction(doc, "network_disconnect", {}),
            { variant: "danger", disabled: !canManage },
          )
        : null,
  ), { cls: ["list-row"] });

  const autoDiscoverRow = row(`${id}/network/auto_discover_row`, [
    column(`${id}/network/auto_discover_info`, [
      text(`${id}/network/auto_discover_label`, S.tfs("ui.network.auto_discover"), ["list-label"]),
      text(`${id}/network/auto_discover_hint`, S.tfs("ui.network.auto_discover_hint"), ["hint"]),
    ], { cls: ["grow"] }),
    press(
      `${id}/network/auto_discover`,
      S.tfs(autoOn ? "ui.network.auto_discover_on" : "ui.network.auto_discover_off"),
      scriptAction(doc, "network_auto_discover", autoOn ? "false" : "true"),
      { variant: autoOn ? "selected" : "default", disabled: !canManage },
    ),
  ], { cls: ["list-row"] });

  return Section(
    `${id}/network/current`,
    S.tfs("ui.network.current"),
    some(statusRow, macRow, parentRow, autoDiscoverRow),
    { cls: ["network-section"] },
  );
}

function hubsSection(
  id: string,
  doc: DocumentIdentity,
  network: DeviceNetworkView | undefined,
  active: boolean,
): UiNode {
  const canManage = active && network !== undefined && network.can_manage !== false && network.hardwired !== true;
  const rows = (Array.isArray(network?.hubs) ? network.hubs : []).slice(0, 32);
  const items = rows.map((hub, index) => {
    const rowId = `${id}/network/hubs/${index}`;
    const mac = typeof hub.mac === "string" ? hub.mac : "";
    const name = typeof hub.name === "string" && hub.name.length > 0 ? hub.name : mac;
    const distance = typeof hub.distance === "number" && Number.isFinite(hub.distance)
      ? Math.round(hub.distance)
      : 0;
    const badge = hubBadge(hub);
    const connected = hub.connected === true;
    const online = hub.online === true;
    const joinDisabled = !canManage
      || !mac
      || connected
      || hub.available !== true
      || !online;
    const subNodes = some(
      mac ? text(`${rowId}/mac`, mac, ["hint", "mono"]) : null,
      badge ? text(`${rowId}/badge`, badge.text, ["hint", badge.tone]) : null,
    );
    return row(rowId, [
      column(`${rowId}/info`, some(
        row(`${rowId}/head`, [
          text(`${rowId}/name`, name, ["list-label"]),
          text(`${rowId}/distance`, S.tfs("ui.network.distance", { tiles: String(distance) }), ["hint"]),
        ], { cls: ["network-hub-head"] }),
        subNodes.length ? row(`${rowId}/sub`, subNodes, { cls: ["network-hub-sub"] }) : null,
      ), { cls: ["grow"] }),
      press(
        `${rowId}/join`,
        S.tfs(connected ? "ui.network.joined" : "ui.network.join"),
        scriptAction(doc, "network_join", mac),
        { variant: connected ? (online ? "selected" : "default") : "primary", disabled: joinDisabled },
      ),
    ], { cls: ["list-row"] });
  });
  return Section(
    `${id}/network/hubs`,
    S.tfs("ui.network.available"),
    items.length
      ? items
      : [text(`${id}/network/hubs/empty`, S.tfs("ui.network.available_empty"), ["hint"])],
    { cls: ["network-section"] },
  );
}

/** Render Connection status, Available networks, and optional Connected clients. */
export function networkPanel(
  id: string,
  doc: DocumentIdentity,
  network: DeviceNetworkView | undefined,
  active: boolean,
  options: NetworkPanelOptions = {},
): UiNode[] {
  return some(
    currentSection(id, doc, network, active),
    hubsSection(id, doc, network, active),
    options.clients ?? null,
  );
}
