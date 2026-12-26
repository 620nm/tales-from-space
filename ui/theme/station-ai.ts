// Shared typed presentation for the station AI's inline UI nodes.
import type { StyleProps } from "@lunatic/ui";
import { edge, shade } from "./parts";
import {
  alpha, amber, amberLine, bright, dim, faceLine, field, ink,
  red, redLine, ruleLine, surface, teal, titleFace, titleLine,
} from "./tokens";

export const stationAiStyle = {
  panel: {
    minWidth: 0, minHeight: 0, padding: 0, gap: 0, overflow: "hidden",
    backgroundColor: alpha(surface, 0.98), border: edge(titleLine), borderRadius: 4,
    boxShadow: shade, pointerEvents: "auto", fontFamily: "sans", fontSize: 12, color: ink,
  },
  toolbar: {
    width: "100%", alignItems: "center", gap: 5, minWidth: 0, paddingTop: 7, paddingBottom: 7,
    paddingLeft: 8, paddingRight: 8, backgroundColor: titleFace, borderBottom: edge(titleLine),
  },
  heading: { minWidth: 104, gap: 2, alignItems: "start" },
  title: {
    fontFamily: "mono", fontSize: 14, fontWeight: 700, letterSpacing: 1,
    textTransform: "uppercase", color: bright, whiteSpace: "nowrap",
  },
  connection: {
    fontFamily: "mono", fontSize: 10, letterSpacing: 0.8,
    textTransform: "uppercase", whiteSpace: "nowrap",
  },
  online: { color: teal },
  offline: { color: red },
  toolbarButton: { minWidth: 28, minHeight: 28, paddingLeft: 6, paddingRight: 6, fontSize: 11 },
  recall: { minWidth: 28, minHeight: 28, paddingLeft: 7, paddingRight: 7, fontSize: 11 },
  summary: {
    alignItems: "center", flexWrap: "wrap", gap: 5, paddingTop: 7, paddingBottom: 6,
    paddingLeft: 9, paddingRight: 9, borderBottom: edge(ruleLine),
  },
  stat: {
    paddingTop: 3, paddingBottom: 3, paddingLeft: 6, paddingRight: 6,
    fontFamily: "mono", fontSize: 10, color: dim, backgroundColor: alpha(field, 0.82),
    border: edge(faceLine), borderRadius: 2,
  },
  host: { fontFamily: "mono", fontSize: 10, color: dim },
  note: {
    marginTop: 5, marginBottom: 4, paddingTop: 5, paddingBottom: 5,
    paddingLeft: 8, paddingRight: 8, backgroundColor: alpha(amber, 0.08),
    border: edge(amberLine), borderRadius: 2, color: bright,
  },
  cleared: {
    minWidth: 0, whiteSpace: "normal", lineHeight: 1.25,
    marginTop: 5, marginBottom: 4, paddingTop: 5, paddingBottom: 5,
    paddingLeft: 8, paddingRight: 8, backgroundColor: alpha(teal, 0.1),
    border: edge(teal), borderRadius: 2, color: bright,
  },
  report: { alignSelf: "start", minWidth: 28, minHeight: 28, paddingLeft: 8, paddingRight: 8, fontSize: 10 },
  core: {
    marginTop: 4, paddingTop: 3, paddingBottom: 3, paddingLeft: 7, paddingRight: 7,
    borderLeft: edge(teal), color: dim, fontSize: 11,
  },
  pilot: {
    minWidth: 0, fontFamily: "mono", fontSize: 11, color: amber,
    whiteSpace: "normal", lineHeight: 1.2, marginTop: 3,
  },
  pilotRepair: { minWidth: 0, fontSize: 11, fontWeight: 600, color: bright, whiteSpace: "normal", marginTop: 3 },
  tabs: {
    alignItems: "center", gap: 3, marginTop: 5, marginBottom: 5,
    borderBottom: edge(ruleLine), paddingBottom: 4,
  },
  tab: { minWidth: 0, minHeight: 28, flexGrow: 1, paddingLeft: 4, paddingRight: 4, fontSize: 10, whiteSpace: "nowrap" },
  tabSelected: { backgroundColor: alpha(teal, 0.16), outline: edge(teal), outlineOffset: -1 },
  sectionTitle: {
    marginTop: 4, marginBottom: 2, fontFamily: "mono", fontSize: 10, fontWeight: 700,
    letterSpacing: 0.8, textTransform: "uppercase", color: dim,
  },
  deviceRow: {
    alignItems: "center", gap: 5, minWidth: 0, paddingTop: 3, paddingBottom: 3,
    paddingLeft: 4, paddingRight: 4, backgroundColor: alpha(field, 0.7),
    border: edge(ruleLine), borderRadius: 2,
  },
  deviceSelect: {
    flexGrow: 1, minWidth: 80, minHeight: 30, justifyContent: "start", textAlign: "left",
    paddingLeft: 6, paddingRight: 6, whiteSpace: "normal", fontSize: 12,
  },
  deviceSummary: { minWidth: 78, maxWidth: 112, gap: 1, alignItems: "start" },
  deviceStatus: { fontSize: 11, color: ink },
  location: { fontFamily: "mono", fontSize: 9, color: dim, whiteSpace: "nowrap" },
  alert: {
    flexShrink: 0, alignSelf: "center", paddingTop: 2, paddingBottom: 2,
    paddingLeft: 4, paddingRight: 4, fontFamily: "mono", fontSize: 9,
    color: bright, backgroundColor: alpha(red, 0.18), border: edge(redLine), borderRadius: 2,
  },
  focus: {
    gap: 4, marginTop: 6, paddingTop: 7, paddingBottom: 7, paddingLeft: 8, paddingRight: 8,
    backgroundColor: alpha(field, 0.84), border: edge(faceLine), borderRadius: 2,
  },
  focusHeading: { alignItems: "center", justifyContent: "space-between", gap: 6 },
  focusName: { minWidth: 0, fontSize: 13, fontWeight: 700, color: bright },
  address: { flexShrink: 0, fontFamily: "mono", fontSize: 10, color: dim },
  detail: { minWidth: 0, fontSize: 11, color: ink, whiteSpace: "normal" },
  operation: { minHeight: 28, fontSize: 11, whiteSpace: "normal" },
  choice: { minWidth: 0, minHeight: 28, paddingLeft: 7, paddingRight: 7, fontSize: 10, whiteSpace: "normal" },
  shellRow: {
    alignItems: "center", justifyContent: "space-between", gap: 8, marginTop: 3,
    paddingTop: 5, paddingBottom: 5, paddingLeft: 6, paddingRight: 6,
    backgroundColor: alpha(field, 0.7), border: edge(ruleLine), borderRadius: 2,
  },
  shellSummary: { minWidth: 0, gap: 2 },
  shellName: { minWidth: 0, fontSize: 12, fontWeight: 700, color: ink, whiteSpace: "normal" },
  shellRepair: { minWidth: 0, maxWidth: 248, fontSize: 11, lineHeight: 1.2, color: dim, whiteSpace: "normal" },
  deploy: { minHeight: 28, maxWidth: 112, fontSize: 11, flexShrink: 0, whiteSpace: "normal" },
  laws: { gap: 5 },
  law: {
    paddingTop: 7, paddingBottom: 7, paddingLeft: 8, paddingRight: 8,
    backgroundColor: alpha(field, 0.7), border: edge(ruleLine), borderRadius: 2,
    color: ink, fontSize: 12, lineHeight: 1.35,
  },
  empty: { paddingTop: 8, paddingBottom: 8, color: dim, fontStyle: "italic" },
  pager: { alignItems: "center", justifyContent: "space-between", gap: 8 },
  pageButton: { minHeight: 28, fontSize: 11 },
  page: { fontFamily: "mono", fontSize: 10, color: dim },
  watchPane: {
    minWidth: 0, minHeight: 0, padding: 5, gap: 4, overflow: "hidden",
    backgroundColor: alpha(surface, 0.98), border: edge(titleLine), borderRadius: 4,
    boxShadow: shade, pointerEvents: "auto",
  },
  watchToolbar: { alignItems: "center", minWidth: 0, gap: 4 },
  watchTitle: {
    minWidth: 0, fontFamily: "mono", fontSize: 10, color: bright,
    whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis",
  },
  stopWatch: { minHeight: 28, minWidth: 28, fontSize: 10, paddingLeft: 5, paddingRight: 5 },
  watchViewport: { width: "100%", minHeight: 0, flexGrow: 1, pointerEvents: "none", height: 176 },
  remoteStage: { position: "absolute", overflow: "hidden", pointerEvents: "none" },
  remoteLayer: { position: "absolute", left: 0, top: 0, right: 0, bottom: 0 },
} satisfies Record<string, StyleProps>;
