// The chrome both of this pack's packages share: the kit drawn with the
// station's roles, the few kit classes whose geometry the roles cannot
// reach, and the typed controls and row vocabulary of this pack's own.
// A later rule for a class wins, so each restatement carries only what
// differs (docs/pack-ui/components.md).
import type { UiStyleRule } from "@lunatic/ui";
import { kitTheme, rule } from "@lunatic/ui";
import { roles } from "./roles";
import { edge, press, shade, sprite } from "./parts";
import {
  alpha, amber, amberLine, bright, dim, faceLine, faint, field, ink, line, redLine, ruleLine, teal,
} from "./tokens";

const kit = kitTheme(roles);
const isTone = (seen: UiStyleRule): boolean => seen.class.startsWith("tone-");

export const kitRules: UiStyleRule[] = [
  ...kit.filter((seen) => !isTone(seen)),

  // A floating surface: one flat fill, one hairline, one soft drop. It
  // clips; what must scroll is a `Screen`'s body (ui/view.ts `screen`).
  rule("pane", {
    fontFamily: "sans", lineHeight: 1.4, minWidth: 200, maxWidth: 560,
    border: edge(line), boxShadow: shade,
  }),
  rule("titlebar", { gap: 8, paddingBottom: 5, marginBottom: 4, borderBottom: edge(ruleLine) }),
  rule("titlebar-title", { color: bright }),
  rule("section-title", { fontFamily: "mono", fontSize: 15, letterSpacing: 1, borderBottom: edge(ruleLine) }),
  rule("list-row", { paddingTop: 3, paddingBottom: 3, borderBottom: edge(ruleLine) }),
  rule("list-label", { fontSize: 13 }),
  rule("list-value", { fontSize: 13, fontWeight: 700 }),
  rule("notice", { color: teal, fontStyle: "normal" }),
  // A reading's tone outranks the ink of whatever wears it, a notice included.
  ...kit.filter(isTone),
  rule("cell", { paddingTop: 2, paddingBottom: 2 }),
  // Presses: a flat face, a hairline, a 2px corner; the accented ones
  // keep a darker edge than their ink.
  rule("btn", { minHeight: 28, minWidth: 28, fontSize: 12, paddingTop: 4, paddingBottom: 4, paddingLeft: 8, paddingRight: 8, ...press }),
  rule("btn", { color: bright }, "hover"),
  rule("btn", { opacity: 0.6, cursor: "not-allowed" }, "disabled"),
  rule("btn-default", { border: edge(line) }),
  rule("btn-ghost", { border: edge(faceLine) }),
  rule("btn-primary", { border: edge(amberLine) }),
  rule("btn-danger", { border: edge(redLine) }),
  rule("btn-selected", { outline: edge(teal, 2), outlineOffset: -2 }),
  rule("btn-selected", { backgroundColor: alpha(teal, 0.4) }, "hover"),
  // Flat chrome controls stay borderless while inheriting `btn-ghost`.
  rule("titlebar-close", { border: edge("transparent") }),
  rule("btn-chrome-close", { border: edge("transparent") }),
  rule("tab", { border: edge("transparent") }),
  // pointer-events inherits, so a press in a group the station shows
  // through hands every click to the floor unless it says otherwise.
  rule("choice", { minHeight: 30 }),
  rule("choice-hit", press),
  // A card listed with no press to take: its name, picture and address
  // step back to the contrast a disabled press wears, while the badge
  // saying why keeps its own; nothing lights under the pointer.
  rule("choice-label", { opacity: 0.45 }, { within: "choice-unavailable" }),
  rule("choice-icon", { opacity: 0.45 }, { within: "choice-unavailable" }),
  rule("choice-detail", { opacity: 0.6 }, { within: "choice-unavailable" }),
  rule("choice-unavailable", { backgroundColor: field }, "hover"),
  rule("choice-hit", { cursor: "not-allowed" }, { state: "disabled", within: "choice-unavailable" }),

  // Typed fields: a well with the pane's frame color.
  rule("entry", {
    flexGrow: 1, minWidth: 0, minHeight: 28, color: ink, fontSize: 12,
    backgroundColor: field, border: edge(line), borderRadius: 2,
    paddingTop: 4, paddingBottom: 4, paddingLeft: 6, paddingRight: 6,
    ...press,
  }),
  // Focus lights the edge in place: an outline over the rest border,
  // never a border a state turns on (docs/pack-ui/box-model.md).
  rule("entry", { outline: edge(teal), outlineOffset: -1 }, "focus"),
  rule("num", { flexGrow: 0, width: 88, textAlign: "right" }),
  rule("area", {
    width: "100%", minHeight: 220, color: ink,
    fontFamily: "mono", fontSize: 11, lineHeight: 1.45,
    backgroundColor: field, border: edge(line), borderRadius: 2,
    paddingTop: 5, paddingBottom: 5, paddingLeft: 6, paddingRight: 6,
    userSelect: "text",
    ...press,
  }),
  rule("area", { outline: edge(teal), outlineOffset: -1 }, "focus"),

  // A check's box: a well with the control's edge, filled while it is on.
  rule("check-box", { backgroundColor: field, border: edge(line) }),
  rule("check-box", { backgroundColor: teal, outline: edge(ink) }, "checked"),

  // Words and pictures in a row.
  rule("hint", { color: dim, fontFamily: "sans", fontSize: 11, fontStyle: "italic" }),
  rule("marker", { color: amber, fontSize: 11 }),
  rule("grow", { flexGrow: 1, minWidth: 0 }),
  rule("mono", { fontFamily: "mono" }),
  rule("icon", sprite),
  rule("fname", { flexGrow: 1, minWidth: 0, textAlign: "left" }),
  rule("fsize", { color: faint, fontSize: 11, flexShrink: 0 }),
  rule("pname", { color: ink, fontSize: 12, textAlign: "left" }),
  rule("stock", { color: dim, fontSize: 11, textAlign: "right" }),
  // Placement a node asks for by name rather than inline; `fit` is a
  // screen as tall as its content, up to whatever caps it, not the room.
  rule("centered", { alignItems: "center", justifyContent: "center" }),
  rule("at-end", { marginLeft: "auto" }),
  rule("fit", { height: "auto", flexGrow: 0 }),
];
