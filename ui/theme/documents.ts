// The surfaces a document opens in: the host window's parts the pack
// paints, a document's head strip and body, the readout hierarchy
// inside it, and the action strip. Appended after `kit.ts`.
import type { UiStyleRule } from "@lunatic/ui";
import { rule } from "@lunatic/ui";
import { edge, none, stroke } from "./parts";
import {
  alpha, amberLine, dim, face, faceLine, field, ink, raised, red, ruleLine, surface, teal,
  titleFace, titleLine,
  paper, paperInk,
} from "./tokens";

export const documentRules: UiStyleRule[] = [
  // Host window parts: the title strip, its entity icon, and a body whose
  // padding belongs to the document drawn inside it (docs/pack-ui/style-host.md).
  rule("window-title", {
    minHeight: 24, alignItems: "center", gap: 6, paddingTop: 5, paddingBottom: 5, paddingLeft: 9, paddingRight: 9,
    textTransform: "uppercase", backgroundColor: titleFace, borderBottom: edge(titleLine),
    fontFamily: "mono", fontSize: 11, letterSpacing: 1, color: ink,
  }),
  rule("window-icon", {
    width: 18, height: 18, flexGrow: 0, flexShrink: 0, alignSelf: "center",
    imageRendering: "pixelated", pointerEvents: "none",
  }),
  // The body hands scrolling down to the Screen laid in it
  // (docs/pack-ui/components.md, "Scrolling and the height chain").
  rule("window-body", { display: "flex", flexDirection: "column", padding: 0, overflow: "hidden" }),
  rule("window-close", {
    width: 28, minWidth: 28, height: 28, padding: 0, fontFamily: "mono", fontSize: 17, color: ink,
    backgroundColor: "transparent", border: none, borderRadius: 3,
  }),
  rule("window-close", { backgroundColor: raised }, "hover"),
  // The tail under a fresh window, pointing back at the control it came
  // out of: the same amber every other "this is yours" mark wears.
  rule("window-caret", { backgroundColor: amberLine }),

  // A document window: a head strip that reads as part of the title bar.
  rule("doc-pane", { padding: 0, gap: 0, maxWidth: "100%", backgroundColor: surface, border: edge(titleLine), borderRadius: 5, overflow: "hidden" }),
  rule("doc-heading", { fontSize: 15, fontWeight: 700, color: ink, minWidth: 0 }),
  // A device's heading carries its address and link state, small.
  rule("doc-head", { alignItems: "center", gap: 8, minWidth: 0 }),
  rule("doc-heading-meta", { fontFamily: "mono", fontSize: 11, color: dim, whiteSpace: "nowrap" }),
  // The link state keeps its reading's tone: no color here.
  rule("doc-heading-state", { fontFamily: "mono", fontSize: 11, whiteSpace: "nowrap" }),
  rule("doc-unavailable", { fontSize: 11, color: ink }),
  rule("shelf-notice", {
    paddingBottom: 6, marginBottom: 4, borderBottom: edge(ruleLine),
    fontSize: 12, fontStyle: "italic", color: dim,
  }),
  rule("toolbar", { paddingTop: 8, paddingBottom: 8, paddingLeft: 12, paddingRight: 12, borderBottom: edge(titleLine) }, { within: "doc-pane" }),
  rule("screen-footer", { paddingTop: 8, paddingBottom: 8, paddingLeft: 12, paddingRight: 12, borderTop: edge(titleLine) }, { within: "doc-pane" }),
  rule("doc-body", { padding: 12, gap: 6 }),
  rule("slider", { accentColor: teal, color: ink }),
  rule("analyzer-head", { alignItems: "center", gap: 8 }),
  rule("analyzer-icon", { width: 24, height: 24, flexShrink: 0, imageRendering: "pixelated", pointerEvents: "none" }),
  rule("analyzer-target", { fontSize: 14, fontWeight: 700, color: ink, minWidth: 0 }),

  // Unified power line cards for power bridges and multi-cell batteries.
  rule("power-line-card", {
    width: "100%", minWidth: 0, gap: 4,
    paddingTop: 6, paddingBottom: 6, paddingLeft: 8, paddingRight: 8,
    backgroundColor: alpha(field, 0.7), border: edge(faceLine), borderRadius: 2,
  }),
  rule("power-line-head", { justifyContent: "space-between", alignItems: "center", gap: 8, width: "100%", minWidth: 0 }),
  rule("power-line-label", { fontFamily: "mono", fontSize: 11, fontWeight: 700, letterSpacing: 0.5, textTransform: "uppercase", color: ink }),
  rule("power-line-flow-in", { fontFamily: "mono", fontSize: 12, fontWeight: 700, color: teal, whiteSpace: "nowrap" }),
  rule("power-line-flow-out", { fontFamily: "mono", fontSize: 12, fontWeight: 700, color: red, whiteSpace: "nowrap" }),
  rule("power-line-flow-dead", { fontFamily: "mono", fontSize: 12, fontWeight: 700, color: dim, whiteSpace: "nowrap" }),
  rule("power-line-controls", { alignItems: "center", gap: 4, width: "100%", minWidth: 0, flexWrap: "wrap" }),
  rule("power-line-modes", { alignItems: "center", gap: 4, flexWrap: "wrap" }),
  rule("power-line-reserve", { marginLeft: "auto" }),
  rule("power-line-btn", {
    minHeight: 28, minWidth: 0, fontSize: 11, whiteSpace: "nowrap",
    paddingTop: 3, paddingBottom: 3, paddingLeft: 7, paddingRight: 7,
  }),
  rule("power-side-heading", {
    fontFamily: "mono", fontSize: 11, fontWeight: 700, letterSpacing: 0.5,
    textTransform: "uppercase", color: dim, marginTop: 4,
  }),

  // A module readout: eyebrow, heading, stat blocks, then its rows. A
  // stat's own label is an eyebrow too.
  rule("mod-eyebrow", { justifyContent: "space-between", gap: 8, fontFamily: "mono", fontSize: 11, letterSpacing: 1, textTransform: "uppercase", color: dim }),
  rule("mod-head", { fontSize: 15, fontWeight: 700, lineHeight: 1.2, color: ink, marginTop: 14, marginBottom: 14 }),
  rule("mod-stats", { gap: 25, flexWrap: "wrap", marginBottom: 4 }),
  rule("mod-stat-value", { fontFamily: "mono", fontSize: 23, fontWeight: "bold", lineHeight: 1, color: ink }),
  rule("mod-unit", { fontSize: 11, color: dim, fontStyle: "normal" }),
  rule("gauge", { height: 6, marginTop: 12, marginBottom: 4, backgroundColor: field, border: edge(titleLine), borderRadius: 0, accentColor: teal }),
  rule("module-row", { alignItems: "center", justifyContent: "space-between", gap: 15, marginTop: 8, fontSize: 11 }),
  rule("mod-pill", {
    minWidth: 64, fontSize: 11, paddingTop: 4, paddingBottom: 4, paddingLeft: 13, paddingRight: 13,
    borderRadius: 2, color: ink, backgroundColor: face, border: edge(faceLine),
  }),

  // Action groups wrap within the control region above the hands.
  rule("action-strip", { width: "100%", flexWrap: "wrap", alignItems: "end", justifyContent: "end", gap: 8, pointerEvents: "none" }),
  rule("action-group", { position: "relative", minWidth: 0, maxWidth: "100%", flexShrink: 1, paddingTop: 0, gap: 4, alignItems: "end" }),
  rule("action-buttons", { display: "flex", minWidth: 0, maxWidth: "100%", whiteSpace: "nowrap", flexDirection: "row-reverse", alignItems: "end", gap: 4 }),
  rule("group-label", { whiteSpace: "nowrap", fontFamily: "mono", fontSize: 11, letterSpacing: 1, textTransform: "uppercase", color: ink, textShadow: stroke }),
  rule("ability", {
    position: "relative", width: 34, height: 34, minWidth: 34, padding: 0, alignItems: "center", justifyContent: "center",
    backgroundColor: alpha(face, 0.87), border: edge(titleLine), borderRadius: 2, overflow: "hidden",
  }),
  rule("ability", { backgroundColor: alpha(raised, 0.87) }, "hover"),
  rule("ability-icon", { width: 32, height: 32, pointerEvents: "none" }),
  rule("action-button", { minHeight: 34, maxWidth: 180, whiteSpace: "normal", minWidth: 44, fontSize: 12, paddingLeft: 6, paddingRight: 6, backgroundColor: face, border: edge(faceLine), borderRadius: 2 }),

  // Physical documents keep their own paper and handwriting surfaces.
  rule("paper-identity", { alignItems: "center", justifyContent: "space-between", gap: 8 }),
  rule("paper-title", { fontFamily: "patrick-hand", fontSize: 22, color: ink }),
  rule("paper-sheet", { display: "block", backgroundColor: paper, color: paperInk, padding: 14, minHeight: 280, whiteSpace: "pre-wrap", fontFamily: "patrick-hand", fontSize: 22, lineHeight: 1.25 }),
  rule("paper-line", { display: "inline", fontFamily: "patrick-hand", fontSize: 22, lineHeight: 1.25, color: paperInk, whiteSpace: "pre-wrap" }),
  rule("paper-committed", { fontWeight: 400 }),
  // Source-driven matrices flow within their owning document body.
  rule("writing-markup-heading", { fontFamily: "sans", fontSize: 15, lineHeight: 1.1, fontWeight: 700, whiteSpace: "normal" }),
  rule("writing-markup-caption", { fontFamily: "sans", fontSize: 11, lineHeight: 1.1, fontWeight: 700, whiteSpace: "normal" }),
  rule("writing-markup-flow", { width: "100%", minWidth: 0, gap: 4 }),
  rule("writing-markup-flow", { color: paperInk }, { within: "paper-sheet" }),
  rule("writing-markup-table", { width: "100%", minWidth: 0, gap: 0, fontFamily: "mono", fontSize: 13, lineHeight: 1.1 }),
  rule("writing-markup-cell", { minWidth: 0, paddingLeft: 2, paddingRight: 2, paddingTop: 1, paddingBottom: 1, textAlign: "center", whiteSpace: "normal" }),
  rule("writing-markup-cell-text", { fontFamily: "mono", fontSize: 13, lineHeight: 1.1, whiteSpace: "normal" }),
  rule("writing-markup-header-cell", { fontSize: 13, fontWeight: 700, letterSpacing: 0, textTransform: "none", paddingBottom: 0, borderBottom: edge(titleLine) }),
  rule("writing-markup-row-label", { fontWeight: 700, textAlign: "left" }),
  rule("writing-markup-paragraph", { fontFamily: "sans", fontSize: 13, lineHeight: 1.1, whiteSpace: "normal" }),
  rule("writing-markup-header-cell", { color: paperInk }, { within: "paper-sheet" }),
  rule("writing-markup-header-cell", { color: paperInk }, { within: "fax-paper" }),
  rule("writing-markup-header-cell", { color: paperInk }, { within: "copier-paper" }),
  rule("paper-label", { flexShrink: 0, whiteSpace: "nowrap", fontFamily: "mono", fontSize: 11, textTransform: "uppercase", letterSpacing: 1, color: dim }),
  rule("fax-identity", { width: "100%", alignItems: "center", gap: 12, flexWrap: "wrap" }),
  rule("fax-controls", { width: "100%", alignItems: "center", gap: 6, flexWrap: "wrap", paddingBottom: 8, borderBottom: edge(titleLine) }),
  rule("fax-name-entry", { minWidth: 100, flexGrow: 1 }),
  rule("fax-count", { fontFamily: "mono", fontSize: 11, color: dim }),
  rule("fax-body", { width: "100%", alignItems: "start", gap: 10, paddingTop: 10 }),
  rule("fax-paper", { display: "block", backgroundColor: paper, color: paperInk, padding: 12, minHeight: 160 }),
  rule("fax-directory-side", { gap: 8, minWidth: 0 }),
  rule("fax-directory", { gap: 4, width: "100%", minWidth: 0 }),
  rule("fax-directory-row", { alignItems: "center", justifyContent: "space-between", gap: 5, width: "100%", minWidth: 0, overflow: "hidden" }),
  rule("fax-directory-name", { minWidth: 0, flexGrow: 1, overflow: "hidden", textOverflow: "ellipsis", whiteSpace: "nowrap" }),
  rule("fax-directory-target", { width: 58, minWidth: 58, flexShrink: 0, paddingLeft: 3, paddingRight: 3, whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }),
  rule("fax-directory-nav", { justifyContent: "space-between", alignItems: "center", paddingTop: 6, minWidth: 0 }),
  rule("fax-directory-page", { flexShrink: 0, minWidth: 76, whiteSpace: "nowrap" }),
  rule("fax-directory-previous", { width: 58, minWidth: 58, flexShrink: 0, paddingLeft: 3, paddingRight: 3, whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }),
  rule("fax-directory-next", { width: 36, minWidth: 36, flexShrink: 0, paddingLeft: 3, paddingRight: 3, whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }),
  rule("copier-identity", { alignItems: "center", justifyContent: "space-between", gap: 8 }),
  rule("copier-controls", { width: "100%", alignItems: "center", gap: 8, paddingBottom: 8, borderBottom: edge(titleLine) }),
  rule("copier-paper", { display: "block", backgroundColor: paper, color: paperInk, padding: 12, minHeight: 180 }),
  rule("embedded-root-badge", { fontFamily: "mono", fontWeight: 700, letterSpacing: 1 }),
  rule("embedded-actor-row", { alignItems: "center", gap: 4 }),
  rule("embedded-client-head", { alignItems: "center", gap: 6 }),
  rule("embedded-tabs", { minHeight: 32, borderRadius: 2, borderBottom: none }, { within: "doc-pane" }),
  rule("network-hub-head", { alignItems: "center", gap: 6, flexWrap: "wrap" }),
  rule("network-hub-sub", { alignItems: "center", gap: 6, flexWrap: "wrap" }),
  rule("network-section", {
    padding: 8, backgroundColor: alpha(surface, 0.92), border: edge(alpha(dim, 0.65)),
  }, { within: "computer-screen" }),
  rule("audit-section", {
    padding: 8, backgroundColor: alpha(surface, 0.92), border: edge(alpha(dim, 0.65)),
  }, { within: "computer-screen" }),
  rule("desktop-apps-bar", { width: "100%", flexWrap: "wrap" }),
  rule("cam-monitor-pane", { width: "100%", height: "100%", minWidth: 0, minHeight: 0 }),
  rule("cam-grid", { width: "100%", height: "100%", gap: 6, minWidth: 0, minHeight: 0 }),
  rule("cam-grid-row", { width: "100%", gap: 6, minWidth: 0, minHeight: 0 }),
  rule("cam-pane", {
    padding: 6, gap: 4, flexGrow: 1, minWidth: 160, minHeight: 0,
    backgroundColor: alpha(field, 0.85), border: edge(faceLine), borderRadius: 3,
  }),
  ...([25, 50, 75] as const).map((pct) => rule(`cam-span-${pct}`, { flexGrow: pct / 100 })),
  rule("cam-pane-head", { alignItems: "center", gap: 4, width: "100%", minWidth: 0 }),
  rule("cam-viewport-frame", {
    position: "relative", width: "100%", minHeight: 110,
    backgroundColor: field, border: edge(titleLine), borderRadius: 2, overflow: "hidden",
  }),
  rule("cam-controls-row", { alignItems: "center", gap: 3, flexWrap: "wrap" }),
  rule("cam-chip", {
    minHeight: 22, minWidth: 0, fontSize: 10, whiteSpace: "nowrap",
    paddingTop: 2, paddingBottom: 2, paddingLeft: 5, paddingRight: 5,
  }),
];
