// Reusable Embedded System chrome: per-document Control / Networking / Logs
// tabs and privileged Connected Clients section (with Disconnect). Audit
// history is delegated to `ui/documents/audit-history.ts`.
import type { UiNode } from "@lunatic/ui";
import { Section, Tabs } from "@lunatic/ui";
import type { DeviceNetworkView, DocumentIdentity } from "./document-model";
import { scriptAction } from "./document-action";
import { isStaleRemoteKey } from "./hud-scope";
import {
  auditHistoryPanel,
  defaultAuditActionLabel,
  type AuditActorKind,
  type AuditHistoryOptions,
  type AuditHistoryRow,
} from "./documents/audit-history";
import { networkPanel } from "./documents/network-panel";
import { bind, column, press, row, some, text } from "./view";
import * as S from "./strings";

export {
  auditHistoryPanel,
  defaultAuditActionLabel,
  type AuditActorKind,
  type AuditHistoryOptions,
  type AuditHistoryRow,
};

export type EmbeddedClientKind = "embedded" | "laptop" | "silicon";
export type EmbeddedActorKind = AuditActorKind;
export type EmbeddedHistoryRow = AuditHistoryRow;
export type EmbeddedTab = "control" | "network" | "logs";

export interface EmbeddedClientRow {
  mac?: string;
  name?: string;
  kind?: EmbeddedClientKind | string;
  user_name?: string | null;
  connected_tick?: number;
}

export interface EmbeddedSystemFields {
  source_mode?: "embedded" | "remote_app" | string;
  network_online?: boolean;
  revoked?: boolean;
  self_mac?: string;
  privileged?: boolean;
  network?: DeviceNetworkView;
  clients?: EmbeddedClientRow[];
  history?: AuditHistoryRow[];
}

export interface EmbeddedTabsOptions {
  showNetwork?: boolean;
  showLogs?: boolean;
}

const embeddedTab = new Map<string, EmbeddedTab>();

/** Forget selected embedded-system tabs for documents no longer open. */
export function retainEmbeddedTabs(open: DocumentIdentity[], prefix = "doc"): void {
  const scopePrefix = `${prefix}/`;
  const live = new Set(open.map((doc) => `${prefix}/${doc.id}/${doc.generation}`));
  for (const key of embeddedTab.keys()) {
    if (key.startsWith(scopePrefix) && !live.has(key)) embeddedTab.delete(key);
  }
}

/** Drop remote embedded-system tab choices outside the active remote camera. */
export function sweepRemoteEmbeddedTabs(activePrefix: string | null): void {
  for (const key of embeddedTab.keys()) {
    if (isStaleRemoteKey(key, activePrefix)) embeddedTab.delete(key);
  }
}

/** Local Control / Networking / Logs tab bar pinned in an embedded window's toolbar. */
export function embeddedTabs(
  id: string,
  _doc: DocumentIdentity,
  state: EmbeddedSystemFields,
  options: EmbeddedTabsOptions = {},
): { tab: EmbeddedTab; bar: UiNode } {
  const showNetwork = options.showNetwork ?? (state.network !== undefined || state.privileged === true);
  const showLogs = options.showLogs ?? (state.history !== undefined || state.privileged === true);
  const memory = id;
  const remembered = embeddedTab.get(memory);
  const tab: EmbeddedTab = remembered === "network" && showNetwork
    ? "network"
    : remembered === "logs" && showLogs
      ? "logs"
      : "control";
  embeddedTab.set(memory, tab);

  const tabDefs: { key: EmbeddedTab; label: string }[] = [
    { key: "control", label: S.tfs("ui.embedded.tab_control") },
    ...(showNetwork ? [{ key: "network" as const, label: S.tfs("ui.embedded.tab_network") }] : []),
    ...(showLogs ? [{ key: "logs" as const, label: S.tfs("ui.embedded.tab_logs") }] : []),
  ];

  const rawTabs = Tabs(`${id}/embedded-tabs`, tabDefs.map((entry) => {
    const eventId = `${id}/tab/${entry.key}`;
    return {
      key: entry.key,
      label: entry.label,
      selected: entry.key === tab,
      event: bind(eventId, entry.key === tab ? () => undefined : () => {
        embeddedTab.set(memory, entry.key);
        return undefined;
      }),
    };
  }), { cls: ["workspace-tabs", "embedded-tabs"] });

  const bar: UiNode = {
    ...rawTabs,
    children: rawTabs.children?.map((child, index) => {
      const key = tabDefs[index]?.key ?? "control";
      const isSelected = key === tab;
      return {
        ...child,
        id: `${id}/tab/${key}`,
        class: [
          ...(child.class ?? []),
          "workspace-tab",
          ...(isSelected ? ["workspace-tab-active"] : []),
        ],
      };
    }),
  };

  return { tab, bar };
}

function clientKindLabel(kind: string | undefined): string {
  if (kind === "embedded") return S.tfs("ui.embedded.kind_embedded");
  if (kind === "silicon") return S.tfs("ui.embedded.kind_silicon");
  return S.tfs("ui.embedded.kind_laptop");
}

function clientsSection(
  id: string,
  doc: DocumentIdentity,
  state: EmbeddedSystemFields,
  active: boolean,
): UiNode {
  const rows = (Array.isArray(state.clients) ? state.clients : []).slice(0, 16);
  const items = rows.map((client, index) => {
    const mac = typeof client.mac === "string" ? client.mac : "";
    const rowId = `${id}/clients/${index}`;
    const isSelf = Boolean(state.self_mac && mac && state.self_mac === mac);
    const title = client.user_name && client.user_name.length > 0
      ? S.tfs("ui.embedded.client_with_user", {
        name: client.name ?? mac,
        user: client.user_name,
      })
      : (client.name ?? mac);
    return row(rowId, some(
      text(`${rowId}/kind`, clientKindLabel(client.kind), ["chip", "chip-key"]),
      column(`${rowId}/info`, some(
        row(`${rowId}/head`, some(
          text(`${rowId}/name`, title, ["list-label"]),
          isSelf ? text(`${rowId}/self`, S.tfs("ui.embedded.this_device"), ["hint"]) : null,
        ), { cls: ["embedded-client-head"] }),
        mac ? text(`${rowId}/mac`, mac, ["hint"]) : null,
      ), { cls: ["grow"] }),
      client.kind === "laptop"
        ? press(
            `${rowId}/disconnect`,
            S.tfs("ui.embedded.disconnect"),
            scriptAction(doc, "disconnect_client", mac),
            { variant: "danger", disabled: !active || !mac },
          )
        : null,
    ), { cls: ["list-row"] });
  });
  return Section(`${id}/clients`, S.tfs("ui.embedded.clients"), [
    ...items,
    ...(items.length ? [] : [text(`${id}/clients/empty`, S.tfs("ui.embedded.clients_empty"), ["hint"])]),
  ]);
}

/** Connected Clients section for privileged viewers, or null otherwise. */
export function embeddedClientsSection(
  id: string,
  doc: DocumentIdentity,
  state: EmbeddedSystemFields,
  active: boolean,
): UiNode | null {
  if (state.privileged !== true) return null;
  return clientsSection(id, doc, state, active);
}

/** Padded Networking tab body combining link controls and connected clients. */
export function embeddedNetworkTab(
  id: string,
  doc: DocumentIdentity,
  state: EmbeddedSystemFields,
  active: boolean,
): UiNode {
  return column(
    `${id}/tab/network-body`,
    networkPanel(id, doc, state.network, active, {
      clients: embeddedClientsSection(id, doc, state, active),
    }),
    { cls: ["doc-body"] },
  );
}

/** Padded Logs tab body wrapping the shared audit history section. */
export function embeddedLogsTab(
  id: string,
  state: EmbeddedSystemFields,
  options?: AuditHistoryOptions,
): UiNode {
  return column(
    `${id}/tab/logs-body`,
    [auditHistoryPanel(id, state.history, options)],
    { cls: ["doc-body"] },
  );
}
