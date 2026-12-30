import { Chip, Gauge, Notice, Section, Stack, Table, type UiNode } from "@lunatic/ui";
import { scriptAction } from "../document-action";
import type { DocumentIdentity, MatterVaultView } from "../document-model";
import { renderLabel } from "../labels";
import * as S from "../strings";
import { column, icon, press, some, text } from "../view";

function inventory(
  id: string,
  doc: DocumentIdentity,
  state: MatterVaultView,
  active: boolean,
): UiNode {
  const conveyor = state.role === "matter_conveyor";
  const lathe = state.role === "department_lathe" || state.role === "protolathe";
  const online = active && state.connected && state.powered;
  const header = [S.tfs("ui.vault.materials")];
  if (!conveyor) header.push(S.tfs("ui.vault.local"), S.tfs("ui.vault.eject"));
  if (state.role !== "matter_lockbox") header.push(S.tfs("ui.vault.vault"));
  if (lathe) header.push(S.tfs("ui.vault.request"), S.tfs("ui.vault.send"));
  if (!Array.isArray(state.materials) || !state.materials.length)
    return text(`${id}/empty`, S.tfs("ui.document.empty"), ["hint"]);

  const rows = state.materials.map((item) => {
    const key = `${id}/material/${item.id}`;
    const material = renderLabel(item.label);
    const cells = [
      Stack(`${key}/item`, some(
        icon(`${key}/icon`, item.sprite),
        text(`${key}/name`, material, ["pname", "grow"]),
      ), { gap: 4, align: "center" }),
    ];
    const control = (act: string, caption: string, label: string, enabled: boolean): UiNode =>
      press(`${id}/${act}/${item.id}`, caption, scriptAction(doc, act, item.id), {
        label, tooltip: label, disabled: !enabled,
      });
    const all = S.tfs("ui.vault.all");
    const stocked = active && state.powered && item.local_count > 0;
    if (!conveyor) {
      cells.push(
        text(`${key}/local`, item.local_count, ["list-value"]),
        Stack(`${key}/eject`, [
          control("eject", "1", S.tfs("ui.vault.eject_one", { material }), stocked),
          control("empty", all, S.tfs("ui.vault.eject_all", { material }), stocked),
        ], { gap: 4, wrap: true }),
      );
    }
    if (state.role !== "matter_lockbox") {
      const count = conveyor || state.connected ? item.vault_count : S.NO_READING;
      cells.push(text(`${key}/vault`, count, ["list-value"]));
    }
    if (lathe) {
      cells.push(
        Stack(`${key}/request`, [
          control("request", "1", S.tfs("ui.vault.request_amount", { count: 1, material }), online && item.vault_count >= 1),
          control("batch", "10", S.tfs("ui.vault.request_amount", { count: 10, material }), online && item.vault_count >= 10),
        ], { gap: 4, wrap: true }),
        control("send", all, S.tfs("ui.vault.send_all", { material }), online && stocked),
      );
    }
    return cells;
  });
  return Table(`${id}/inventory`, header.map((_, i) => i === 0 ? "1fr" : "auto"), rows, { header });
}

function designs(
  id: string,
  doc: DocumentIdentity,
  state: MatterVaultView,
  active: boolean,
): UiNode {
  const designs = Array.isArray(state.designs) ? state.designs : [];
  const materials = Array.isArray(state.materials) ? state.materials : [];
  const rows = designs.map((design) => {
    const key = `${id}/design/${design.id}`;
    const material = materials.find((item) => item.id === design.material_id);
    const cost = S.tfs("ui.vault.cost", { count: design.cost, material: renderLabel(design.material) });
    const name = renderLabel(design.label);
    return [
      icon(`${key}/icon`, design.sprite) ?? text(`${key}/icon`, ""),
      text(`${key}/name`, name, ["pname"]),
      column(`${key}/stock`, some(
        text(`${key}/cost`, cost, ["stock"]),
        material && material.local_count < design.cost
          ? text(`${key}/missing`, S.tfs("ui.vault.shortfall", { count: design.cost - material.local_count }), ["marker"])
          : null,
      )),
      press(`${id}/fabricate/${design.id}`, S.tfs("research.lathe.print"), scriptAction(doc, "fabricate", design.id), {
        variant: "primary",
        disabled: !active || !state.powered,
        label: S.tfs("ui.vault.print", { name }),
      }),
    ];
  });
  return Section(`${id}/designs`, S.tfs("research.lathe.designs_heading"), [
    rows.length
      ? Table(`${id}/designs/table`, [32, "1fr", "auto", "auto"], rows)
      : text(`${id}/designs/empty`, S.tfs("ui.document.empty"), ["hint"]),
  ]);
}

/** Disconnected machines retain local ejection and can print from local stock. */
export function matterVaultParts(
  id: string,
  doc: DocumentIdentity,
  state: MatterVaultView,
  active: boolean,
): { toolbar: UiNode[]; body: UiNode[] } {
  const conveyor = state.role === "matter_conveyor";
  const tone = !state.powered ? "tone-off" : state.connected ? "tone-on" : "tone-idle";
  const toolbar = [
    text(`${id}/connection`, renderLabel(state.status), ["mono", tone]),
    press(`${id}/refresh`, S.tfs("research.console.refresh"), scriptAction(doc, "refresh"), {
      cls: ["at-end"], variant: "ghost", disabled: !active || !state.powered,
    }),
  ];
  const body: UiNode[] = [];
  const notice = !state.powered && !conveyor
    ? S.tfs("ui.vault.manual")
    : renderLabel(state.notice);
  if (notice) body.push(Notice(`${id}/notice`, notice, { tone: "idle" }));
  const totals = [
    Chip(`${id}/stock`, S.tfs(conveyor ? "ui.vault.vault" : "ui.vault.local"),
      S.tfs("ui.vault.capacity", { used: state.used, capacity: state.capacity })),
    Chip(`${id}/queue`, S.tfs("ui.vault.transfers"), String(state.queued)),
  ];
  if (conveyor) {
    totals.push(
      Chip(`${id}/left`, S.tfs("ui.vault.left"), String(state.left)),
      Chip(`${id}/right`, S.tfs("ui.vault.right"), String(state.right)),
    );
  }
  body.push(Stack(`${id}/totals`, totals, { gap: 6, wrap: true }));
  if (conveyor && state.charge_j != null && state.capacity_j && state.capacity_j > 0) {
    body.push(
      text(`${id}/charge`, S.tfs("ui.vault.charge", {
        charge: (state.charge_j / 1000).toFixed(1),
        capacity: state.capacity_j / 1000,
      }), ["mono"]),
      Gauge(`${id}/gauge`, Math.min(1, Math.max(0, state.charge_j / state.capacity_j))),
    );
  }
  body.push(inventory(id, doc, state, active));
  if (state.role === "department_lathe") body.push(designs(id, doc, state, active));
  return { toolbar, body };
}
