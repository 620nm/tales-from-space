// Dense device workspace chrome. Controls use their own compact hierarchy;
// navigation keeps the established tab classes and selected treatment.
import type { UiStyleRule } from "@lunatic/ui";
import { rule } from "@lunatic/ui";
import { edge, none } from "./parts";
import { alpha, bright, dim, field, ink, line, ruleLine, screen, surface, teal } from "./tokens";

export const deviceWorkspaceStyles: UiStyleRule[] = [
  rule("workspace-tabs", {
    width: "100%", minWidth: 0, minHeight: 36, alignItems: "stretch", gap: 0,
    backgroundColor: alpha(screen, 0.96), borderBottom: edge(ruleLine),
  }),
  rule("workspace-tab", {
    minHeight: 28, minWidth: 72, paddingLeft: 11, paddingRight: 11,
    color: dim, backgroundColor: "transparent", border: none,
    borderRadius: 0, fontFamily: "mono", fontSize: 12,
  }),
  rule("workspace-tab-active", {
    color: bright, backgroundColor: alpha(surface, 0.6),
    borderBottom: edge(teal, 2), outline: none, outlineOffset: 0,
  }),
  rule("workspace-lock", { position: "relative", height: 32, flexShrink: 0 }, { within: "workspace-heading" }),
  rule("btn-icon", {
    position: "absolute", left: 0, top: 0, width: 32, height: 32,
    pointerEvents: "none", zIndex: 1,
  }, { within: "workspace-lock" }),
  rule("workspace-link-lock", {
    minWidth: 64, minHeight: 28, paddingLeft: 30, paddingRight: 8,
    whiteSpace: "nowrap",
  }, { within: "workspace-heading" }),
  rule("workspace-program-strip", {
    width: "100%", minWidth: 0, minHeight: 34, alignItems: "center", gap: 8,
    paddingTop: 5, paddingBottom: 5, paddingLeft: 9, paddingRight: 9,
    backgroundColor: alpha(surface, 0.9), borderBottom: edge(line),
  }),
  rule("workspace-program-summary", {
    alignItems: "center", gap: 8, minWidth: 0, flexGrow: 1, color: dim, fontFamily: "mono", fontSize: 11,
    whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis",
  }),
  rule("workspace-controls-body", {
    width: "100%", minWidth: 0, minHeight: 0, flexShrink: 0, gap: 8,
  }),
  rule("workspace-control-grid", {
    display: "grid", width: "100%", minWidth: 0, gap: 8, alignItems: "start",
    gridTemplateColumns: { repeat: "auto-fit", min: 400, max: "1fr" },
  }),
  rule("workspace-control-card", {
    width: "100%", minWidth: 0, minHeight: 0, flexShrink: 0, gap: 6, padding: 8,
    backgroundColor: alpha(field, 0.95), border: edge(line), borderRadius: 0,
  }),
  rule("workspace-control-header", {
    width: "100%", minWidth: 0, minHeight: 40, alignItems: "center", gap: 8,
    paddingBottom: 6, borderBottom: edge(ruleLine),
  }),
  rule("workspace-control-icon", { width: 24, height: 24, flexShrink: 0 }),
  rule("workspace-control-identity", { minWidth: 0, flexGrow: 1, gap: 1 }),
  rule("workspace-control-name", {
    minWidth: 0, color: ink, fontFamily: "mono", fontSize: 15,
    fontWeight: "bold", lineHeight: 1.15, whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis",
  }),
  rule("workspace-control-address-row", { minWidth: 0, alignItems: "center", gap: 7 }),
  rule("workspace-control-address", {
    minWidth: 0, flexGrow: 1, color: dim, fontFamily: "mono", fontSize: 11,
    whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis",
  }),
  rule("workspace-control-status", { flexShrink: 0, fontFamily: "mono", fontSize: 11, whiteSpace: "nowrap" }),
  rule("workspace-control-disabled", {
    color: dim, fontSize: 11, paddingTop: 4, paddingBottom: 4,
    borderBottom: edge(ruleLine),
  }),
  rule("workspace-details-body", { width: "100%", minWidth: 0, minHeight: 0, gap: 6 }),
];
