// Reusable Embedded System chrome: Connected Clients (with Disconnect) and
// Audit History (distinguishing `root` console access from authenticated users
// and silicon units). Any embedded-system document can append
// `embeddedClientsAndHistory(...)` in one line.
import type { UiNode } from "@lunatic/ui";
import { Section, Stack } from "@lunatic/ui";
import type { DocumentIdentity } from "./document-model";
import { scriptAction } from "./document-action";
import { column, press, row, some, text } from "./view";
import * as S from "./strings";

export type EmbeddedClientKind = "embedded" | "laptop" | "silicon";
export type EmbeddedActorKind = "root" | "user" | "silicon";

export interface EmbeddedClientRow {
  mac?: string;
  name?: string;
  kind?: EmbeddedClientKind | string;
  user_name?: string | null;
  connected_tick?: number;
}

export interface EmbeddedHistoryRow {
  tick?: number;
  actor_kind?: EmbeddedActorKind | string;
  actor_name?: string | null;
  source_mac?: string | null;
  source_name?: string | null;
  action?: string;
  detail?: string | null;
}

export interface EmbeddedSystemFields {
  source_mode?: "embedded" | "remote_app" | string;
  network_online?: boolean;
  revoked?: boolean;
  self_mac?: string;
  privileged?: boolean;
  clients?: EmbeddedClientRow[];
  history?: EmbeddedHistoryRow[];
}

export interface EmbeddedChromeOptions {
  /** Localizes one audit action code + optional detail for the owning device. */
  actionLabel?: (action: string, detail?: string | null) => string;
}

function clientKindLabel(kind: string | undefined): string {
  if (kind === "embedded") return S.tfs("ui.embedded.kind_embedded");
  if (kind === "silicon") return S.tfs("ui.embedded.kind_silicon");
  return S.tfs("ui.embedded.kind_laptop");
}

function defaultActionLabel(action: string, detail?: string | null): string {
  if (action === "disconnect_client") {
    return S.tfs("ui.embedded.audit_disconnect_client", { mac: detail ?? "" });
  }
  return action;
}

function actorBadge(baseId: string, entry: EmbeddedHistoryRow): UiNode {
  if (entry.actor_kind === "root") {
    return text(`${baseId}/actor`, S.tfs("ui.embedded.actor_root"), ["chip", "chip-key", "embedded-root-badge"]);
  }
  const actorName = entry.actor_name && entry.actor_name.length > 0
    ? entry.actor_name
    : S.tfs("ui.embedded.actor_unknown");
  if (entry.actor_kind === "silicon") {
    return row(`${baseId}/actor`, [
      text(`${baseId}/actor/tag`, S.tfs("ui.embedded.actor_silicon"), ["chip", "chip-key"]),
      text(`${baseId}/actor/name`, actorName, ["list-label"]),
    ], { cls: ["embedded-actor-row"] });
  }
  return text(`${baseId}/actor`, actorName, ["list-label"]);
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

function historySection(
  id: string,
  state: EmbeddedSystemFields,
  actionLabel: (action: string, detail?: string | null) => string,
): UiNode {
  const raw = Array.isArray(state.history) ? state.history.slice(-32) : [];
  const entries = [...raw].reverse();
  const items = entries.map((entry, index) => {
    const rowId = `${id}/history/${index}`;
    const actionText = actionLabel(entry.action ?? "", entry.detail);
    const source = entry.source_name || entry.source_mac || "";
    const tick = typeof entry.tick === "number" && Number.isFinite(entry.tick)
      ? Math.round(entry.tick).toString()
      : "0";
    const meta = source
      ? S.tfs("ui.embedded.history_meta", { source, tick })
      : S.tfs("ui.embedded.history_tick", { tick });
    return column(rowId, [
      row(`${rowId}/top`, [
        actorBadge(rowId, entry),
        text(`${rowId}/action`, actionText, ["grow", "list-value"]),
      ], { cls: ["list-row"] }),
      text(`${rowId}/meta`, meta, ["hint"]),
    ], { cls: ["card"] });
  });
  return Section(`${id}/history`, S.tfs("ui.embedded.history"), [
    ...(items.length
      ? [Stack(`${id}/history/list`, items, { dir: "column", gap: 4 })]
      : [text(`${id}/history/empty`, S.tfs("ui.embedded.history_empty"), ["hint"])]),
  ]);
}

/** Shared Connected Clients + Audit History sections for privileged viewers. */
export function embeddedClientsAndHistory(
  id: string,
  doc: DocumentIdentity,
  state: EmbeddedSystemFields,
  active: boolean,
  options: EmbeddedChromeOptions = {},
): UiNode[] {
  if (state.privileged !== true) return [];
  const formatAction = options.actionLabel ?? defaultActionLabel;
  return [
    clientsSection(id, doc, state, active),
    historySection(id, state, formatAction),
  ];
}
