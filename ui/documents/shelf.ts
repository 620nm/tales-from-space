// Pack-authored shelf board (`content/lib/vending.luau`): pictured products
// under their declared group headings, sending `vend` script actions.
import type { UiNode } from "@lunatic/ui";
import { Section, Table } from "@lunatic/ui";
import type { DocumentIdentity, ShelfProduct, ShelfState } from "../document-model";
import { scriptAction } from "../document-action";
import { column, icon, press, some, text } from "../view";
import * as S from "../strings";

const COLUMNS = [32, "1fr", "auto", "auto"] as const;

function productRow(
  id: string,
  doc: DocumentIdentity,
  product: ShelfProduct,
  index: number,
  active: boolean,
): UiNode[] {
  const key = `${id}/product/${index}`;
  return [
    icon(`${key}/icon`, product.sprite) ?? text(`${key}/icon`, ""),
    column(`${key}/description`, some(
      text(`${key}/name`, product.label, ["pname"]),
      (product.stock ?? 0) <= 0 ? text(`${key}/unavailable`, S.tfs("ui.document.stock_empty"), ["hint"]) : null,
    )),
    text(`${key}/stock`, String(product.stock ?? 0), ["stock"]),
    press(
      `${key}/vend`,
      S.VEND,
      scriptAction(doc, "vend", product.item),
      {
        variant: "primary",
        disabled: !active || (product.stock ?? 0) <= 0,
      },
    ),
  ];
}

/** One block per category, in the order the pack's catalog declared. */
export function shelfBody(
  id: string,
  doc: DocumentIdentity,
  state: ShelfState,
  active: boolean,
): UiNode[] {
  const notice = state.notice?.trim()
    ? [text(`${id}/notice`, state.notice, ["shelf-notice", "hint"])]
    : [];
  const products = state.products ?? [];
  if (!products.length) return [...notice, text(`${id}/empty`, S.tfs("ui.document.empty"), ["hint"])];
  const groups: { name: string; rows: UiNode[][] }[] = [];
  for (const [index, product] of products.entries()) {
    const name = product.category ?? "";
    let group = groups[groups.length - 1];
    if (!group || group.name !== name) {
      group = { name, rows: [] };
      groups.push(group);
    }
    group.rows.push(productRow(id, doc, product, index, active));
  }
  return [
    ...notice,
    ...groups.map((group, place) => {
      const key = `${id}/shelf/${place}`;
      const table = Table(`${key}/table`, [...COLUMNS], group.rows);
      return group.name
        ? Section(key, group.name, [table])
        : Section(key, S.STOCK, [table]);
    }),
  ];
}
