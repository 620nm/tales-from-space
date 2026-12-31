// Pack-authored material build roster (`content/lib/material_build.luau`):
// what each recipe costs, which one is armed, and the `select` script action.
import type { UiNode } from "@lunatic/ui";
import { Table } from "@lunatic/ui";
import type { BuildState, DocumentIdentity } from "../document-model";
import { scriptAction } from "../document-action";
import { column, icon, press, some, text } from "../view";
import * as S from "../strings";

/** The construction roster: what a recipe costs, and which one is armed. */
export function buildBody(
  id: string,
  doc: DocumentIdentity,
  state: BuildState,
  active: boolean,
): UiNode[] {
  const armed = state.armed ?? "";
  const rows = (state.recipes ?? []).map((recipe, index) => {
    const key = `${id}/recipe/${index}`;
    const selected = armed !== "" && armed === recipe.recipe;
    const craftYield = recipe.craft_yield;
    const isCraft = craftYield != null;
    const name = craftYield != null
      ? S.tfs("ui.shelf.craft_name", {
        name: S.tfs(`entity.${recipe.recipe}.name`),
        count: craftYield,
      })
      : S.tfs(`entity.${recipe.recipe}.name`);
    return [
      icon(`${key}/icon`, recipe.sprite) ?? text(`${key}/icon`, ""),
      column(`${key}/description`, some(
        text(`${key}/name`, name, ["pname"]),
        (recipe.have ?? 0) < (recipe.cost ?? 0)
          ? text(`${key}/unavailable`, S.tfs("ui.document.materials"), ["hint"])
          : null,
      )),
      text(
        `${key}/cost`,
        S.recipeCost(recipe.have ?? 0, recipe.cost ?? 0, recipe.secs ?? 0),
        ["stock"],
      ),
      press(
        `${key}/arm`,
        isCraft ? S.CRAFT : selected ? S.ARMED : S.ARM,
        scriptAction(doc, "select", recipe.recipe),
        {
          variant: !isCraft && selected ? "selected" : "primary",
          disabled: !active || (recipe.have ?? 0) < (recipe.cost ?? 0),
        },
      ),
    ];
  });
  return rows.length
    ? [Table(`${id}/recipes`, [32, "1fr", "auto", "auto"], rows)]
    : [];
}
