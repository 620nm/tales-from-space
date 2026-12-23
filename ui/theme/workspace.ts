// The computer screen: the glass a desktop or a programming workspace is
// drawn on, and what the kit's classes become under it. The glass
// carries `computer-screen` (ui/documents-desktop.ts), so the kit's
// look inside it is scoped with `within` rather than tagged per node.
// The workspace is a kit Screen scrolling sideways, its panes Screens
// of their own: nothing here declares an overflow.
import type { RolePatch, UiStyleRule } from "@lunatic/ui";
import { kitTheme, rule } from "@lunatic/ui";
import { roles, screenRoles } from "./roles";
import { cover, edge, flat, none, stroke } from "./parts";
import { alpha, black, dim, ink, line, phosphor, red, screen, surface, teal } from "./tokens";

const SCREEN = "computer-screen";
const REMOTE_HUD = "remote-hud-layer";
const SCREEN_KIT_CLASSES = [
  "btn", "btn-default", "btn-ghost", "list-value", "card", "gauge", "notice", "section-title",
  "chip", "dialog", "dropdown", "tab", "tab-on",
];

/** The kit classes whose props differ between two role sets, scoped under `within`. */
function scopedKit(classes: string[], from: RolePatch, to: RolePatch, within: string): UiStyleRule[] {
  const base = kitTheme(from);
  const out: UiStyleRule[] = [];
  kitTheme(to).forEach((seen, index) => {
    const plain = base[index]!;
    if (!classes.includes(seen.class)) return;
    const props: Record<string, unknown> = {};
    for (const [key, value] of Object.entries(seen.props))
      if (JSON.stringify(value) !== JSON.stringify(plain.props[key as keyof typeof plain.props])) props[key] = value;
    if (Object.keys(props).length)
      out.push(rule(seen.class, props, { state: seen.state, within }));
  });
  return out;
}

export const workspaceRules: UiStyleRule[] = [
  rule(SCREEN, {
    position: "relative", display: "block", width: "100%", height: "100%", minHeight: 0,
    padding: 0, gap: 0, backgroundColor: screen, border: none, borderRadius: 0, overflow: "hidden",
    fontFamily: "mono", fontSize: 13, color: phosphor,
  }),
  ...scopedKit(SCREEN_KIT_CLASSES, roles, screenRoles, SCREEN),
  rule("entry", { borderRadius: 0 }, { within: SCREEN }),
  rule("area", { borderRadius: 0 }, { within: SCREEN }),
  rule("scroll", { gap: 6 }, { within: SCREEN }),

  rule("desktop-wallpaper", { ...cover, imageRendering: "pixelated", pointerEvents: "none" }),
  rule("computer-workspace", { padding: 8, gap: 6 }),
  rule("computer-off", { backgroundColor: black }),
  rule("computer-remote", { display: "flex", flexDirection: "column", backgroundColor: black }),
  rule("computer-toolbar", { flexShrink: 0, paddingTop: 4, paddingBottom: 4, paddingLeft: 8, paddingRight: 8 }),
  rule("remote-screen-stage", {
    flexGrow: 1, minWidth: 0, minHeight: 0, width: "100%", maxWidth: "100%",
    padding: 0, gap: 0, border: none, borderRadius: 0, boxShadow: flat,
    position: "relative", overflow: "hidden", backgroundColor: black,
  }),
  rule("remote-viewport", { width: "100%", height: "100%", pointerEvents: "auto" }),
  rule("remote-target-name", { fontSize: 12, color: dim, whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }),
  rule("remote-link-badge", { flexShrink: 0 }),
  rule("remote-status-overlay", { alignItems: "center", justifyContent: "center", pointerEvents: "none" }),
  rule("remote-status-note", {
    fontFamily: "mono", fontSize: 12, color: dim, backgroundColor: alpha(black, 0.72),
    paddingTop: 6, paddingBottom: 6, paddingLeft: 10, paddingRight: 10,
    borderRadius: 2, border: edge(line),
  }),
  // Restore station HUD roles and click-through inside the laptop glass.
  rule(REMOTE_HUD, { fontFamily: "sans", fontSize: 12, color: ink, pointerEvents: "none" }),
  ...scopedKit(SCREEN_KIT_CLASSES, screenRoles, roles, REMOTE_HUD),
  // The two inks above are scoped, so a toned value needs its tone scoped too.
  ...kitTheme(roles).filter((seen) => seen.class.startsWith("tone-"))
    .map((seen) => rule(seen.class, seen.props, { within: SCREEN })),
  rule("entry", { borderRadius: 2 }, { within: REMOTE_HUD }),
  rule("area", { borderRadius: 2 }, { within: REMOTE_HUD }),
  rule("scroll", { gap: 4 }, { within: REMOTE_HUD }),
  rule("btn-chrome-close", { border: edge("transparent") }, { within: REMOTE_HUD }),
  rule("tab", { border: edge("transparent"), fontFamily: "mono", fontSize: 11 }, { within: REMOTE_HUD }),
  rule("composer-entry", { backgroundColor: "transparent", border: none, borderRadius: 0 }, { within: REMOTE_HUD }),
  rule("remote-chat", { pointerEvents: "auto", paddingTop: 4, paddingBottom: 4, paddingLeft: 6, paddingRight: 6 }),
  rule("remote-storage-pane", { pointerEvents: "auto" }),
  rule("remote-history-pane", { pointerEvents: "auto", gap: 4, padding: 6 }),
  rule("inspect-toast", { pointerEvents: "auto" }, { within: REMOTE_HUD }),
  rule("rune-stack", {
    backgroundColor: "transparent", border: none, boxShadow: flat, pointerEvents: "none",
  }, { within: REMOTE_HUD }),
  rule("rune", {
    fontFamily: "pixel", fontSize: 11, lineHeight: 1, color: ink,
    backgroundColor: "transparent", border: none, boxShadow: flat, textShadow: stroke,
  }, { within: REMOTE_HUD }),
  // A translucent frame over the wallpaper: the heading, a drive, the reader.
  rule("workspace-frame", { backgroundColor: alpha(surface, 0.92), border: edge(alpha(dim, 0.65)), borderRadius: 0, padding: 8, gap: 6 }),
  rule("workspace-machine-name", { fontSize: 15, fontWeight: "bold" }),
  // The device's address and link state, small beside its name.
  rule("workspace-machine-link", { fontSize: 11, color: dim, whiteSpace: "nowrap" }),
  // The link state beside it keeps its reading's tone: no color here.
  rule("workspace-machine-state", { fontSize: 11, whiteSpace: "nowrap" }),
  rule("workspace-drive-title", { fontSize: 15, fontWeight: "bold" }),
  // A file's two lines wear classes rather than an inline style: two
  // full drives stand at the tree's byte budget (ui/files-drive.ts).
  rule("workspace-file", { flexShrink: 0, gap: 2, paddingBottom: 4, borderBottom: edge(alpha(dim, 0.25)) }),
  rule("workspace-file-selected", { borderLeft: edge(phosphor, 3), paddingLeft: 4, backgroundColor: alpha(phosphor, 0.08) }),
  rule("workspace-drive-full", { fontSize: 11, fontWeight: "bold", borderBottom: edge(phosphor) }),
  rule("workspace-offline", { padding: 16, fontSize: 13, color: dim }),
  rule("workspace-file-head", { alignItems: "center", gap: 4 }),
  rule("workspace-file-name", { flexGrow: 1, minWidth: 0, whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis", textAlign: "left" }),
  // Wraps rather than squeezing: a contact file offers a copy per far drive.
  rule("workspace-file-actions", { justifyContent: "end", alignItems: "center", gap: 3, flexWrap: "wrap" }),
  rule("workspace-editor", { backgroundColor: alpha(surface, 0.9) }),
  rule("workspace-editor-area", { flexGrow: 1, backgroundColor: alpha(screen, 0.9) }),
  // A program's changed lines: small mono that breaks anywhere. The tint
  // repeats what each line's mark says.
  rule("workspace-diff", { gap: 8, fontFamily: "mono", fontSize: 11, lineHeight: 1.45, overflowWrap: "anywhere" }),
  rule("workspace-diff-removed", { backgroundColor: alpha(red, 0.14) }),
  rule("workspace-diff-added", { backgroundColor: alpha(teal, 0.14) }),
];
