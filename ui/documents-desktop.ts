// Laptop scripts supply wallpaper, power, and installed `.app` launchers;
// native providers supply files.
import type { Json, ScreenParts, UiNode } from "@lunatic/ui";
import { Pane, Stack, Viewport } from "@lunatic/ui";
import type { DeviceNetworkView, DocumentIdentity, DocumentState, ModuleState, PanelDocument, ScriptState } from "./document-model";
import { documentAction, scriptAction } from "./document-action";
import type { AuditHistoryRow } from "./documents/audit-history";
import { bodyId } from "./files-buffer";
import type { GameplayView } from "./model";
import { isCameraGeneration, isValidCameraKey, remoteHudScope, type HudScope } from "./hud-scope";
import {
  filePanes,
  guard,
  workspaceHeading,
  type DesktopApp,
  type Identity,
  type WorkspaceParts,
} from "./files";
import { refusalDialog } from "./documents-device";
import { icon, panel, press, screen, some, text } from "./view";
import { tfs } from "./strings";

interface DesktopAppData {
  uid?: number;
  name?: string;
  app_id?: string;
  label_key?: string;
  sprite?: string;
}

interface DesktopActiveApp {
  app: string;
  camera_key: string;
  target_id?: string;
  target_name?: string;
}

interface DesktopData {
  kind: "desktop";
  wallpaper?: string;
  powered?: boolean;
  card?: boolean;
  cartridge?: boolean;
  apps?: DesktopAppData[];
  active_app?: DesktopActiveApp | null;
  network?: DeviceNetworkView;
  history?: AuditHistoryRow[];
}

export type RemoteHudRenderer = (view: GameplayView, scope: HudScope) => UiNode[];

export function isDesktop(data: Json | undefined): data is Json & DesktopData {
  return data !== null && typeof data === "object" && !Array.isArray(data) && data.kind === "desktop";
}

export function activeAndroidApp(data: Json | undefined): DesktopActiveApp | null {
  if (!isDesktop(data) || !data.powered) return null;
  const app = data.active_app;
  if (!app || typeof app !== "object" || Array.isArray(app)) return null;
  if (app.app !== "android" || typeof app.camera_key !== "string" || !app.camera_key) return null;
  return {
    app: app.app,
    camera_key: app.camera_key,
    ...(typeof app.target_id === "string" ? { target_id: app.target_id } : {}),
    ...(typeof app.target_name === "string" ? { target_name: app.target_name } : {}),
  };
}

function activeRemote(view?: GameplayView) {
  const remote = view?.state.remote;
  return remote?.active === true && isValidCameraKey(remote.camera)
    && isCameraGeneration(remote.generation)
    ? remote : null;
}

/** Returns the active camera key when a powered desktop document has the
 *  android app open against `view.state.remote`. */
export function openRemoteDesktopCamera(
  view: GameplayView,
  panelDocuments?: readonly PanelDocument[],
): string | null {
  const remote = activeRemote(view);
  if (!remote) return null;
  for (const doc of panelDocuments ?? Object.values(view.documents ?? {})) {
    const state = doc.state as Partial<DocumentState> | undefined;
    if (!state || (state.status !== undefined && state.status < 2)) continue;
    const data = state.document === "script"
      ? (state as Partial<ScriptState>).data
      : (state as Partial<ModuleState>).script?.data;
    const activeApp = activeAndroidApp(data);
    if (activeApp && activeApp.camera_key === remote.camera) return activeApp.camera_key;
  }
  return null;
}

function programming(data: Json | undefined): Record<string, Json> | undefined {
  return data && typeof data === "object" && !Array.isArray(data) && data.kind === "programming" ? data : undefined;
}

export function programmingWallpaper(data: Json | undefined): string | undefined {
  const view = programming(data);
  if (!view) return undefined;
  return view.wallpaper === "wallpaper_moonlake" ? "wallpaper_moonlake" : "wallpaper_bliss";
}

/** The laptop a contact is worked through, as its script names it: the
 *  window's title wears it while the workspace bar names the target. */
export function programmingTool(data: Json | undefined): Identity | undefined {
  const view = programming(data);
  if (!view) return undefined;
  const tool = view.tool;
  if (!tool || typeof tool !== "object" || Array.isArray(tool)) return {};
  return {
    sprite: typeof tool.sprite === "string" ? tool.sprite : undefined,
    name: typeof tool.name === "string" ? tool.name : undefined,
  };
}

/** A contact over a shut lock: the engine composes only the link rows
 *  (`contact_locked`); Unlock is its lock row's own press, so access is
 *  checked natively, success widens this same document and a refusal
 *  comes back as its `refusal` modal. */
export function lockParts(id: string, doc: DocumentIdentity, state: Partial<ModuleState>, active: boolean): ScreenParts {
  const refusal = refusalDialog(id, doc, state);
  return {
    toolbar: [workspaceHeading(id, doc, state, tfs("ui.workspace.locked"), active)],
    body: [Stack(`${id}/lock`, some(
      text(`${id}/lock/hint`, tfs("ui.workspace.locked_hint"), ["workspace-offline"]),
    ), { dir: "column", gap: 8, align: "center", cls: ["workspace-frame"] })],
    ...(refusal ? { overlay: [refusal] } : {}),
  };
}

function installedApps(data: DesktopData): DesktopApp[] {
  if (!Array.isArray(data.apps)) return [];
  const out: DesktopApp[] = [];
  for (const row of data.apps) {
    if (
      row
      && typeof row === "object"
      && typeof row.uid === "number"
      && Number.isInteger(row.uid)
      && row.uid >= 0
      && typeof row.name === "string"
      && row.name.length > 0
    ) {
      out.push({
        uid: row.uid,
        name: row.name,
        appId: typeof row.app_id === "string" ? row.app_id : row.name,
        labelKey: typeof row.label_key === "string" ? row.label_key : undefined,
        sprite: typeof row.sprite === "string" ? row.sprite : undefined,
      });
    }
  }
  return out;
}

export function desktopPane(
  id: string,
  doc: DocumentIdentity,
  state: Partial<ScriptState>,
  active: boolean,
  native?: Partial<ModuleState>,
  view?: GameplayView,
  renderRemoteHud?: RemoteHudRenderer,
): UiNode {
  const data = state.data as Json & DesktopData;
  const ownName = native?.name ?? doc.title;
  const showIdentity = Boolean(ownName) && ownName !== doc.title;
  const androidApp = activeAndroidApp(data);
  if (androidApp) {
    const remoteActionButton = (name: string, label: string, glyph?: string): UiNode => press(
      `${id}/${name}`,
      glyph ?? tfs(label),
      documentAction(doc, name, {}),
      {
        disabled: !active || !state.actions?.some((offered) => offered.id === name),
        ...(glyph ? { label: tfs(label), cls: ["btn-glyph"] } : {}),
      },
    );
    const cameraKey = androidApp.camera_key;
    const validCamera = isValidCameraKey(cameraKey);
    const remote = activeRemote(view);
    const linked = remote?.camera === cameraKey;
    const targetLabel = androidApp.target_name ?? (linked && remote?.label ? remote.label : tfs("ui.app.android"));
    const remoteControls = [
      remoteActionButton("close_app", "ui.desktop.disconnect_app"),
      ...(data.card ? [remoteActionButton("eject_id", "ui.desktop.eject_id")] : []),
      remoteActionButton("power", "ui.desktop.power_off", POWER_GLYPH),
    ];
    const toolbar = Stack(`${id}/heading`, some(
      showIdentity ? icon(`${id}/machine-icon`, native?.owner_sprite ?? doc.owner_sprite, ownName) : null,
      text(`${id}/remote-app-name`, tfs("ui.app.android"), ["workspace-machine-name"]),
      androidApp.target_name
        ? text(`${id}/remote-target-name`, androidApp.target_name, ["remote-target-name", "grow"])
        : text(`${id}/remote-spacer`, "", ["grow"]),
      linked ? text(`${id}/remote-badge`, tfs("ui.remote.active_badge"), ["statusmark", "remote-link-badge"]) : null,
      Stack(`${id}/machine-controls`, remoteControls, { gap: 4, align: "center" }),
    ), { gap: 8, align: "center", cls: ["workspace-frame", "computer-toolbar"], style: { width: "100%" } });
    const stageChildren: UiNode[] = [];
    if (!validCamera) {
      stageChildren.push(text(`${id}/remote-no-signal`, tfs("ui.remote.no_signal"), ["workspace-offline"]));
    } else {
      stageChildren.push(Viewport({
        id: `${id}/remote-viewport`,
        camera: cameraKey,
        interactive: true,
        label: targetLabel,
        cls: ["remote-viewport"],
        style: { position: "absolute", left: 0, top: 0, right: 0, bottom: 0 },
      }));
      if (linked && remote && renderRemoteHud) {
        const remoteView: GameplayView = {
          body: remote.body,
          state: remote.state ?? {},
          documents: remote.documents ?? {},
          log: remote.log ?? [],
        };
        stageChildren.push(panel(
          `${id}/remote-hud`,
          renderRemoteHud(remoteView, remoteHudScope(cameraKey, remote.generation)),
          {
            cls: ["hud", "remote-hud-layer"],
            style: { position: "absolute", left: 0, top: 0, right: 0, bottom: 0 },
          },
        ));
      } else {
        stageChildren.push(panel(
          `${id}/remote-connecting`,
          [text(`${id}/remote-connecting/text`, tfs("ui.remote.connecting"), ["remote-status-note"])],
          {
            cls: ["hud", "remote-status-overlay"],
            style: { position: "absolute", left: 0, top: 0, right: 0, bottom: 0 },
          },
        ));
      }
    }
    const stage = panel(`${id}/remote-stage`, stageChildren, {
      cls: ["remote-screen-stage"],
      style: { width: "100%", minHeight: 0, position: "relative" },
    });
    return Pane(id, [toolbar, stage], {
      cls: ["computer-screen", "computer-remote"],
      style: { width: 1120, maxWidth: "100%" },
    });
  }
  const wallpaper = data.wallpaper === "wallpaper_moonlake" ? "wallpaper_moonlake" : "wallpaper_bliss";
  // The power glyph is the kit's icon press, named by what it does.
  const action = (name: string, label: string, glyph?: string): UiNode => press(
    `${id}/${name}`, glyph ?? tfs(label), name === "power"
      ? guard(id, documentAction(doc, name, {})) : documentAction(doc, name, {}),
    { submit: bodyId(id), disabled: !active || !state.actions?.some((offered) => offered.id === name),
      ...(glyph ? { label: tfs(label), cls: ["btn-glyph"] } : {}) },
  );
  const controls = [
    ...(data.card ? [action("eject_id", "ui.desktop.eject_id")] : []),
    ...(data.cartridge && !data.powered ? [action("eject_cartridge", "ui.desktop.eject_cartridge")] : []),
    action("power", data.powered ? "ui.desktop.power_off" : "ui.desktop.power_on", POWER_GLYPH),
  ];
  const canLaunch = Boolean(data.powered) && Boolean(state.actions?.some((offered) => offered.id === "launch_app"));
  const apps = data.powered ? installedApps(data) : [];
  const desktopExtras = data.powered && (data.network !== undefined || data.history !== undefined)
    ? { network: data.network, history: data.history }
    : undefined;
  const parts: WorkspaceParts = data.powered && native?.stores
    ? filePanes(
      id,
      doc,
      native,
      active,
      controls,
      undefined,
      canLaunch ? { apps, launch: (uid) => scriptAction(doc, "launch_app", String(uid)) } : undefined,
      desktopExtras,
    )
    : { toolbar: [Stack(`${id}/heading`, some(
      showIdentity ? icon(`${id}/machine-icon`, native?.owner_sprite ?? doc.owner_sprite, ownName) : null,
      showIdentity
        ? text(`${id}/machine-name`, ownName, ["workspace-machine-name", "grow"])
        : text(`${id}/machine-status`, tfs("ui.desktop.standby"), ["hint", "grow"]),
      Stack(`${id}/machine-controls`, controls, { gap: 4, align: "center" }),
    ), { gap: 8, align: "center", cls: ["workspace-frame"], style: { width: "100%" } })],
      body: [text(`${id}/offline`, tfs("ui.workspace.offline"), ["workspace-offline"])] };
  return computerPane(id, parts, data.powered ? wallpaper : undefined, !data.powered);
}

const POWER_GLYPH = "⏻";

/** The glass and its page's scroller; Files yields sideways around its panes. */
export function computerPane(id: string, parts: WorkspaceParts, wallpaper?: string, off = false): UiNode {
  return Pane(id, [
    ...(wallpaper ? [{ id: `${id}/wallpaper`, type: "image" as const, asset: wallpaper, class: ["desktop-wallpaper"] }] : []),
    screen(`${id}/workspace`, parts, { cls: ["computer-workspace", ...(off ? ["computer-off"] : [])], axis: parts.bodyAxis ?? "y" }),
  ], { cls: ["computer-screen"], style: { width: 1120, maxWidth: "100%" } });
}
