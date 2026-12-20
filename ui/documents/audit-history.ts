// Unified Audit History / Logs widget shared by embedded-system Logs tabs and
// the laptop desktop Logs tab. Distinguishes `root` console access from
// authenticated users and silicon units.
import type { UiNode } from "@lunatic/ui";
import { Section, Stack } from "@lunatic/ui";
import { column, row, text } from "../view";
import * as S from "../strings";

export type AuditActorKind = "root" | "user" | "silicon";

export interface AuditHistoryRow {
  tick?: number;
  actor_kind?: AuditActorKind | string;
  actor_name?: string | null;
  source_mac?: string | null;
  source_name?: string | null;
  action?: string;
  detail?: string | null;
}

export interface AuditHistoryOptions {
  /** Localizes one audit action code + optional detail for the owning device. */
  actionLabel?: (action: string, detail?: string | null) => string;
}

/** Default localized labels for standard client and device-network events. */
export function defaultAuditActionLabel(action: string, detail?: string | null): string {
  switch (action) {
    case "connect_client":
      return S.tfs("ui.embedded.audit_connect_client", { client: detail ?? "" });
    case "disconnect_client":
      return S.tfs("ui.embedded.audit_disconnect_client", { mac: detail ?? "" });
    case "network_join":
      return S.tfs("ui.network.audit_join", { hub: detail ?? "" });
    case "network_disconnect":
      return S.tfs("ui.network.audit_disconnect", { hub: detail ?? "" });
    default:
      return action;
  }
}

function actorBadge(baseId: string, entry: AuditHistoryRow): UiNode {
  if (entry.actor_kind === "root") {
    return text(
      `${baseId}/actor`,
      S.tfs("ui.embedded.actor_root"),
      ["chip", "chip-key", "embedded-root-badge"],
    );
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

/** Render newest-first bounded audit entries (up to 32) under `${id}/history`. */
export function auditHistoryPanel(
  id: string,
  history: readonly AuditHistoryRow[] | undefined,
  options: AuditHistoryOptions = {},
): UiNode {
  const formatAction = options.actionLabel ?? defaultAuditActionLabel;
  const raw = Array.isArray(history) ? history.slice(-32) : [];
  const entries = [...raw].reverse();
  const items = entries.map((entry, index) => {
    const rowId = `${id}/history/${index}`;
    const actionText = formatAction(entry.action ?? "", entry.detail);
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
  ], { cls: ["audit-section"] });
}
