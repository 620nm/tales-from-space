// The two surfaces that follow the cursor: the card reading what is
// under it, and the menu over what stands on a tile. Their own package,
// in the `overlay` slot, so a hover never re-renders the HUD — the slot
// claims `state.hover` and `state.context` and the host wakes this guest
// for nothing else (docs/pack-ui/sdk.md, "Slots").
import type { GuestUi, UiNode } from "@lunatic/ui";
import { camerasFromView, color, Pane, Stack, t, watchAction } from "@lunatic/ui";
import type { ContextTarget, GameplayView, HoverAction } from "../model";
import { id, isCameraGeneration, isValidCameraKey, MAIN_HUD_SCOPE, remoteHudScope } from "../hud-scope";
import { renderLabel } from "../labels";
import { begin, event, icon, panel, press, row, screen, some, text, type Handler } from "../view";
import { dragMark, gesture, order, PULL } from "../gesture";
import * as S from "../strings";
import { actionStyles } from "./actions";

/** Past this many, a busy target's card stops offering. */
const MAX_SUGGESTIONS = 4;
/** A reason this short reads inline after its label. */
const MAX_INLINE_REASON = 24;

function hoverCard(hover: NonNullable<GameplayView["state"]["hover"]>,
  bindings?: Record<string, readonly string[]>): UiNode {
  const name = hover.name_label ? renderLabel(hover.name_label) : hover.name;
  const rows: HoverAction[] = [...(hover.actions ?? [])];
  const rank = (hint: HoverAction) => hint.group === "suggestion" ? 2 : hint.available ? 0 : 1;
  rows.sort((a, b) => rank(a) - rank(b) || (a.order ?? order(a.gesture)) - (b.order ?? order(b.gesture)));
  const cells: UiNode[] = [];
  let previousGroup = "";
  let previousPresentation = "";
  let suggestions = 0;
  for (const hint of rows) {
    if (hint.group === "suggestion" && ++suggestions > MAX_SUGGESTIONS) continue;
    if (hint.group === "suggestion" && previousGroup !== "suggestion" && !hint.presentation_group)
      cells.push(text("hover/group/suggestion", S.tfs("ui.look.other"), ["hover-group"],
        { gridColumn: { start: 1, span: 2 } }));
    previousGroup = hint.group;
    if (hint.presentation_group && hint.presentation_group !== previousPresentation)
      cells.push(text(`hover/group/${hint.id}`, t(hint.presentation_group), ["hover-group"],
        { gridColumn: { start: 1, span: 2 } }));
    previousPresentation = hint.presentation_group ?? "";
    const keyId = `hover/key/${hint.id}`;
    const keys = gesture(keyId, hint.gesture, false, bindings);
    if (hint.implement?.sprite) keys.children = [...(keys.children ?? []),
      text(`${keyId}/plus`, "+", ["hover-combination-plus"]),
      icon(`${keyId}/implement`, hint.implement.sprite, renderLabel(hint.implement.name), ["hover-implement"])!,
      ...(hint.gesture === PULL ? dragMark(`${keyId}/drag`) : []),
    ];
    if (!hint.available) keys.class = [...(keys.class ?? []), "hover-unavailable"];
    const style = hint.style ? actionStyles[hint.style] : undefined;
    const cls = ["hover-description", ...(style ? [style] : []),
      ...(hint.available ? [] : ["hover-unavailable"])];
    const label = renderLabel(hint.label);
    const reason = hint.detail ? renderLabel(hint.detail) : undefined;
    const inline = !hint.available && reason !== undefined && reason.length <= MAX_INLINE_REASON;
    cells.push(keys, panel(`hover/hint/${hint.id}`, [
      text(`hover/label/${hint.id}`, inline ? `${label} (${reason})` : label, cls),
      ...(hint.requirements ?? []).map((requirement, index) => text(`hover/requirement/${hint.id}/${index}`,
        requirement.count > 1
          ? S.tfs("ui.look.requires_quantity", {
              item: renderLabel(requirement.label), quantity: String(requirement.count),
            })
          : S.tfs("ui.look.requires", { item: renderLabel(requirement.label) }),
        ["hover-requirement"])),
      ...(reason !== undefined && !inline
        ? [text(`hover/detail/${hint.id}`, reason, ["hover-requirement"])] : []),
    ], { cls: ["hover-row"] }));
  }
  // The header's image and every hint's key cell are both the first
  // child of a full-width row inside one padding, so their left edges
  // are the same edge: the card reads as one column, not two.
  return {
    ...Pane("hover", [
      row("hover/title", [
        {
          id: "hover/preview",
          type: "image",
          text: name,
          // A slot's item comes with a sprite and no composed look, so
          // it is drawn the way every other icon is: one named asset.
          ...(hover.appearance
            ? { appearance: hover.appearance }
            : hover.sprite
              ? { asset: hover.sprite }
              : {}),
          class: ["hover-preview"],
        },
        text("hover/name", name, ["hover-title"]),
      ], { cls: ["hover-head"] }),
      panel("hover/actions", cells, { cls: ["hover-actions"] }),
    ], { cls: ["hover-card"] }),
    anchor: "@cursor",
  };
}

function contextPreview(
  nodeId: string,
  target: ContextTarget | undefined,
  label: string,
): UiNode | null {
  if (target?.appearance) {
    return {
      id: nodeId,
      type: "image",
      appearance: target.appearance,
      text: label,
      class: ["icon"],
    };
  }
  const baseIcon = icon(nodeId, target?.sprite, label);
  const tint = target?.color ? color(target.color) : undefined;
  return baseIcon && tint
    ? { ...baseIcon, style: { tint } } // theme-lint: allow the conduit's own paint tint
    : baseIcon;
}

function contextRow(
  index: number,
  target: ContextTarget | undefined,
  pressId: string,
  action: Handler,
  disabled = false,
): UiNode {
  const label = (target?.name_label ? renderLabel(target.name_label) : "") || (target?.name ?? "");
  const preview = contextPreview(`context/${index}/icon`, target, label);
  return Stack(
    `context/${index}`,
    some(
      preview,
      press(
        pressId,
        label,
        action,
        { variant: "ghost", cls: ["fname"], ...(disabled ? { disabled: true } : {}) },
      ),
    ),
    { gap: 4, align: "center" },
  );
}

/** Every row and the close press belong to the same displayed perspective. */
function contextMenu(
  targets: NonNullable<GameplayView["state"]["context"]>,
  remote: GameplayView["state"]["remote"],
  rawView: unknown,
): UiNode | null {
  let hasRemoteMarker = false;
  const hasWatch = targets.some((row) => {
    if (row.watch !== undefined) return true;
    if (row.remote !== undefined || row.generation !== undefined) hasRemoteMarker = true;
    return false;
  });
  if (hasWatch) {
    const watchKey = targets[0]?.watch;
    const generation = targets[0]?.generation;
    const live = camerasFromView(rawView);
    if (
      typeof watchKey !== "string"
      || !isValidCameraKey(watchKey)
      || !isCameraGeneration(generation)
      || !live.some((cam) => cam.key === watchKey)
      || !targets.every((row) => row.watch === watchKey && row.generation === generation)
    ) {
      return null;
    }
    return {
      anchor: "@context",
      ...screen("context", {
        toolbar: [
          text("context-heading", S.TILE_TITLE, ["titlebar-title", "grow"]),
          press(
            `watch/${watchKey}/${generation}/context-close`,
            S.CLOSE_MARK,
            watchAction(watchKey, generation, { kind: "dismiss", panel: "context" }),
            { variant: "ghost", cls: ["btn-chrome-close"] },
          ),
        ],
        body: targets.map((target, index) => {
          const canExamine = target?.inspect === true && target.examine !== undefined;
          const action = canExamine
            ? watchAction(watchKey, generation, { kind: "examine", target: target.examine! })
            : () => undefined;
          return contextRow(
            index,
            target,
            `watch/${watchKey}/${generation}/context/${index}/use`,
            action,
            !canExamine,
          );
        }),
      }, { cls: ["pane"], fit: true, style: { width: 300, maxHeight: "60%" } }),
    };
  }
  let scope = MAIN_HUD_SCOPE;
  if (hasRemoteMarker) {
    if (remote?.active !== true || !isValidCameraKey(remote.camera) || !isCameraGeneration(remote.generation)
      || !targets.every((row) => row.remote === remote.camera && row.generation === remote.generation)) return null;
    scope = remoteHudScope(remote.camera, remote.generation);
  }
  return {
    // The menu opens where the right-click landed. `@context` is the
    // host's own point for that click: the package names it and is never
    // told a coordinate, and the host puts the menu's top-left there,
    // keeps its presses live and clamps it into the slot. The point
    // stands only while this projection does, so the close press still
    // ends the menu (docs/pack-ui/sdk.md, "Spatial overlays").
    anchor: "@context",
    // A screen as tall as its rows, up to the cap, and then scrolling.
    ...screen("context", { toolbar: [
        text("context-heading", S.TILE_TITLE, ["titlebar-title", "grow"]),
        press(id(scope, "context-close"), S.CLOSE_MARK, scope.wrap({ kind: "dismiss", panel: "context" }), {
          variant: "ghost", cls: ["btn-chrome-close"],
        }),
      ], body: targets.map((target, index) => {
        const action = target?.kind === "conduit"
          ? (target.examine !== undefined
              ? scope.wrap({ kind: "examine", target: target.examine })
              : () => undefined)
          : scope.wrap({ kind: "context", target: target?.target ?? null });
        return contextRow(
          index,
          target,
          id(scope, `context/${index}/use`),
          action,
        );
      }) }, { cls: ["pane"], fit: true, style: { width: 300, maxHeight: "60%" } }),
  };
}

const ui: GuestUi = {
  render(raw) {
    const view = raw as unknown as GameplayView;
    begin();
    const state = view.state ?? {};
    const menu = state.context ? contextMenu(state.context, state.remote, raw) : null;
    return Pane("overlay", some(
      !menu && state.hover ? hoverCard(state.hover, state.effectiveBindings) : null,
      menu,
    ), { cls: ["overlay"] });
  },
  onEvent: event,
};
export default ui;
