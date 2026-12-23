// Device workspace pages and local navigation; native providers own every
// operation. Files keeps contact drives beside the reader. Details owns
// connection management; Controls owns reached panels (docs/LAPTOP.md).
import type { ScreenParts, ScrollAxis, UiNode } from "@lunatic/ui";
import { Stack, Tabs, t } from "@lunatic/ui";
import type { DeviceNetworkView, DocumentIdentity, FileRow, ModuleState, StoreRow } from "./document-model";
import { driveLetter, drivePane, plainCopy, type CopyTarget } from "./files-drive";
import { editorGuard, editorPane, type DesktopApp, type DesktopAppLauncher } from "./files-editor";
import { createFileDialog } from "./files-create";
import { programPages, programResetDialog, programSlotRows, programSummary } from "./files-programs";
import { auditHistoryPanel, type AuditHistoryRow } from "./documents/audit-history";
import { networkPanel } from "./documents/network-panel";
import { moduleBody } from "./documents-modules";
import { controlWorkspace } from "./documents-controls";
import { airAlarmBody, airAlarmView, alarmPages } from "./documents/air-alarm";
import { lightBody, lightView } from "./documents/light-page";
import { linkMeta, refusalDialog } from "./documents-device";
import { documentAction } from "./document-action";
import { isStaleRemoteKey } from "./hud-scope";
import { tfs } from "./strings";
import { bodyId, currentBuffer, fileOption, localGuard, retainOpenFileBuffers, pollContinuation, guard } from "./files-buffer";
import { TREE_ROOM, bind, column, icon, nodeCount, panel, press, some, text, type Command } from "./view";

export { retainOpenFileBuffers, sweepRemoteFileBuffers, pollContinuation, guard } from "./files-buffer";

/** The held tool a contact workspace is worked through: the window's title. */
export interface Identity { sprite?: string; name?: string }
export interface WorkspaceParts extends ScreenParts { bodyAxis?: ScrollAxis }
export interface DesktopWorkspaceExtras {
  network?: DeviceNetworkView;
  history?: AuditHistoryRow[];
}

export type { DesktopApp, DesktopAppLauncher } from "./files-editor";

type Owner = "tool" | "target";

/** Which drive each contact side shows, keyed `<id>/<owner>`; never sent. */
const shown = new Map<string, string>();
/** The selected workspace page for each live document scope id. */
type WorkspacePage = "details" | "controls" | "programs" | "files" | "network" | "logs";
const selected = new Map<string, WorkspacePage>();

/** Forget drive, page and program choices for documents no longer open. */
export function retainWorkspaces(open: DocumentIdentity[], prefix = "doc"): void {
  const scopePrefix = `${prefix}/`;
  const live = new Set(open.map((doc) => `${prefix}/${doc.id}/${doc.generation}`));
  for (const memory of [selected, programPages, alarmPages]) {
    for (const key of memory.keys()) {
      if (key.startsWith(scopePrefix) && !live.has(key)) memory.delete(key);
    }
  }
  for (const key of shown.keys()) {
    if (key.startsWith(scopePrefix) && !live.has(key.slice(0, key.lastIndexOf("/")))) {
      shown.delete(key);
    }
  }
}

/** Drop remote drive, page and program choices outside the active remote camera. */
export function sweepRemoteWorkspaces(activePrefix: string | null): void {
  for (const memory of [selected, programPages, alarmPages, shown]) {
    for (const key of memory.keys()) {
      if (isStaleRemoteKey(key, activePrefix)) memory.delete(key);
    }
  }
}

interface Side { key: string; node: UiNode }

/** One contact owner's drives and the one its side shows. B: stands
 *  wherever the owner has a slot, loaded or not. */
interface Shown { owner: Owner; drives: string[]; selected: string; store?: StoreRow }

/** The workspace's own bar: the device (omitted when it duplicates the
 *  window title), its link, native lock action and the machine's controls. */
export function workspaceHeading(id: string, doc: DocumentIdentity, state: Partial<ModuleState>, status: string | undefined,
  active: boolean, controls: UiNode[] = [], showIdentity = true): UiNode {
  const device = state.name ?? doc.title;
  const lock = state.toggles?.find((row) => row.field === "link_lock");
  const lockAction = lock ? documentAction(doc, "toggle", {
    field: "link_lock",
    ...(lock.option == null ? {} : { option: lock.option }),
  }) : undefined;
  const lockButton = lock && lockAction ? (() => {
    const button = press(`${id}/toggle/link_lock/switch`,
      tfs(lock.on ? "ui.workspace.lock" : "ui.workspace.unlock"),
      guard(id, lockAction), {
        icon: lock.on ? "ui_lock_open" : "ui_lock_closed",
        disabled: !active,
        cls: ["workspace-link-lock"],
      });
    return { ...button, class: [...(button.class ?? []), "workspace-lock"] };
  })() : null;
  const linkNode = linkMeta(id, state, ["workspace-machine-link"], ["workspace-machine-state"], true);
  const statusCls = !showIdentity && !linkNode ? ["hint", "grow"] : ["hint"];
  return Stack(`${id}/heading`, some(
    showIdentity ? icon(`${id}/machine-icon`, state.owner_sprite ?? doc.owner_sprite, device) : null,
    showIdentity
      ? text(`${id}/machine-name`, device, ["workspace-machine-name", ...(state.link ? [] : ["grow"])])
      : null,
    linkNode,
    status ? text(`${id}/machine-status`, status, statusCls) : null,
    lockButton,
    controls.length ? Stack(`${id}/machine-controls`, controls, { gap: 4, align: "center" }) : null,
  ), { align: "center", gap: 6, cls: ["workspace-frame", "workspace-heading"], style: { width: "100%" } });
}

function appCaption(app: DesktopApp): string {
  return app.labelKey ? t(app.labelKey) : app.name;
}

/** Merge script-reported app metadata with the live host file list so copied
 *  or deleted `.app` files stay immediately accurate. */
function liveDesktopApps(state: Partial<ModuleState>, launcher: DesktopAppLauncher | undefined): DesktopApp[] {
  if (!launcher) return [];
  const byUid = new Map<number, DesktopApp>();
  for (const app of launcher.apps) byUid.set(app.uid, app);
  const hostFiles = (state.files ?? []).filter((file) => file.store === "host" && file.ext === "app");
  if (!state.files) return launcher.apps;
  return hostFiles.map((file) => {
    const known = byUid.get(file.uid);
    return known ?? { uid: file.uid, name: file.name, appId: file.name };
  });
}

function appsToolbar(
  id: string,
  apps: DesktopApp[],
  launcher: DesktopAppLauncher,
  active: boolean,
): UiNode | null {
  if (!apps.length) return null;
  return Stack(`${id}/apps-bar`, [
    text(`${id}/apps-bar/label`, tfs("ui.desktop.apps"), ["hint"]),
    ...apps.map((app) => press(
      `${id}/app/${app.uid}/launch`,
      appCaption(app),
      launcher.launch(app.uid),
      {
        ...(app.sprite ? { icon: app.sprite } : {}),
        variant: "primary",
        disabled: !active,
      },
    )),
  ], { align: "center", gap: 6, cls: ["workspace-frame", "desktop-apps-bar"] });
}

/** Inject Launch buttons beside `.app` entries on the laptop's host drive and
 *  substitute each app's registered sprite for the fallback `file_disl` icon. */
function attachAppFileActions(
  node: UiNode,
  id: string,
  state: Partial<ModuleState>,
  apps: DesktopApp[],
  launcher: DesktopAppLauncher,
  active: boolean,
): UiNode {
  const hostFiles = (state.files ?? []).filter((file) => file.store === "host");
  const appByUid = new Map<number, DesktopApp>();
  for (const app of apps) appByUid.set(app.uid, app);
  const appByPrefix = new Map<string, { file: FileRow; app?: DesktopApp }>();
  hostFiles.forEach((file, index) => {
    if (file.ext === "app") {
      appByPrefix.set(`${id}/drive/host/file/${index}`, { file, app: appByUid.get(file.uid) });
    }
  });
  if (!appByPrefix.size) return node;

  const visit = (current: UiNode): UiNode => {
    if (current.id?.endsWith("/icon")) {
      const prefix = current.id.slice(0, -"/icon".length);
      const match = appByPrefix.get(prefix);
      if (match) {
        return { ...current, asset: match.app?.sprite ?? "file_disl" };
      }
    }
    if (current.id?.endsWith("/actions")) {
      const prefix = current.id.slice(0, -"/actions".length);
      const match = appByPrefix.get(prefix);
      if (match) {
        const launchButton = press(
          `${prefix}/launch`,
          tfs("ui.desktop.launch_app"),
          launcher.launch(match.file.uid),
          { variant: "primary", disabled: !active },
        );
        return {
          ...current,
          children: [launchButton, ...(current.children ?? [])],
        };
      }
    }
    if (!current.children?.length) return current;
    return { ...current, children: current.children.map(visit) };
  };
  return visit(node);
}

export function filePanes(
  id: string,
  doc: DocumentIdentity,
  state: Partial<ModuleState>,
  active: boolean,
  controls: UiNode[] = [],
  tool?: Identity,
  appLauncher?: DesktopAppLauncher,
  desktopExtras?: DesktopWorkspaceExtras,
): WorkspaceParts {
  const stores = state.stores ?? [];
  const device = state.name ?? doc.title;
  const memory = id;
  const alarm = airAlarmView(state.script?.data);
  const light = lightView(state.script?.data);
  const hasControls = state.script?.linked !== undefined || alarm !== undefined || light !== undefined;
  const hasPrograms = state.program_slots !== undefined;
  const hasNetwork = desktopExtras?.network !== undefined;
  const hasLogs = desktopExtras?.history !== undefined;
  const detailsState = ownState(state);
  const readings = moduleBody(`${id}/information`, doc, detailsState, active);
  const hasDetails = readings.length > 0;
  const remembered = selected.get(memory);
  const page: WorkspacePage = remembered === "details" && hasDetails
    ? "details"
    : remembered === "controls" && hasControls
      ? "controls"
      : remembered === "programs" && hasPrograms
        ? "programs"
        : remembered === "network" && hasNetwork
          ? "network"
          : remembered === "logs" && hasLogs
            ? "logs"
            : remembered === "files" || !hasControls
              ? "files"
              : "controls";
  selected.set(memory, page);
  // Keep target identity when remote-programming a different device; suppress
  // redundant self-title on a plain desktop whose window title already matches.
  const showIdentity = Boolean(tool) || (Boolean(device) && device !== doc.title);
  const heading = workspaceHeading(id, doc, state,
    tool ? tfs("ui.workspace.connected") : state.link ? undefined : tfs("ui.workspace.ready"),
    active, controls, showIdentity);
  const tabs = workspaceTabs(id, doc, state, page, hasDetails, hasControls, hasPrograms, hasNetwork, hasLogs);
  const desktopApps = liveDesktopApps(state, appLauncher);
  const appsBar = appLauncher ? appsToolbar(id, desktopApps, appLauncher, active) : null;
  const summary = hasPrograms
    ? programSummary(id, doc, state, active, localGuard(id, () => {
        selected.set(memory, "programs");
    }))
    : null;
  let toolbar = some(heading, appsBar, tabs, summary);
  let body: UiNode[];
  if (page === "details") {
    body = [panel(`${id}/details-body`, readings, {
      cls: ["workspace-details-body"],
      style: { width: "100%" },
    })];
  } else if (page === "controls") {
    const own = alarm ? airAlarmBody(id, doc, alarm, active) : light ? lightBody(id, doc, light, active) : [];
    body = [panel(`${id}/controls-body`, [
      ...(own.length ? [column(`${id}/device-page`, own, { cls: ["workspace-frame"] })] : []),
      ...controlWorkspace(id, doc, state, active, nodeCount([...toolbar, ...own])),
    ], {
      cls: ["workspace-controls-body"], style: { width: "100%" },
    })];
  } else if (page === "programs") {
    body = [panel(`${id}/programs-body`, [programSlotRows(id, doc, state, active, tool !== undefined)], {
      cls: ["workspace-frame"], style: { width: "100%" },
    })];
  } else if (page === "network") {
    body = [panel(`${id}/network-body`, networkPanel(id, doc, desktopExtras?.network, active), {
      cls: ["workspace-details-body"], style: { width: "100%" },
    })];
  } else if (page === "logs") {
    body = [panel(`${id}/logs-body`, [auditHistoryPanel(id, desktopExtras?.history)], {
      cls: ["workspace-details-body"], style: { width: "100%" },
    })];
  } else {
    const [rawLeft, right] = tool
      ? contactSides(id, doc, state, tool.name ?? "", device, active)
      : plainSides(id, doc, state, active);
    const left = rawLeft && appLauncher && !tool
      ? { ...rawLeft, node: attachAppFileActions(rawLeft.node, id, state, desktopApps, appLauncher, active) }
      : rawLeft;
    // The reader takes what the tree has left: two full drives alone can
    // approach the budget, and one node over faults the whole desktop.
    const spent = nodeCount(some(heading, appsBar, tabs, summary, left?.node ?? null, right?.node ?? null));
    const editor = editorPane(
      id,
      doc,
      state,
      active,
      TREE_ROOM - spent,
      !tool ? desktopApps : undefined,
      !tool ? appLauncher : undefined,
    );
    const children = some(
      left?.node ?? null,
      editor,
      right?.node ?? null,
    );
    const primaryId = `doc/${doc.id}/${doc.generation}`;
    body = [{ ...panel(`${id}/panes`, children, { style: { width: "100%", height: "100%", minWidth: 740 } }), split: {
      key: id === primaryId ? `computer/${doc.id}/${doc.generation}` : `${id}/split`,
      // A contact side's copy press names the far side's drive and
      // owner, so its panes start wider than a plain desktop's.
      panes: [
        ...(left ? [{ key: left.key, initialWidth: tool ? 224 : 184, minWidth: 152 }] : []),
        { key: "editor", minWidth: 280, flexible: true },
        ...(right ? [{ key: right.key, initialWidth: tool ? 224 : 184, minWidth: 152 }] : []),
      ],
    } }];
    toolbar = attachSourceSubmit(toolbar, id, bodyId(id));
  }
  const refusal = refusalDialog(id, doc, state);
  const confirmation = editorGuard(id, doc, state, active)
    ?? (tool ? programResetDialog(id, doc, state, active) : null);
  return {
    bodyAxis: page === "files" ? "x" : "y",
    toolbar,
    body,
    overlay: refusal ? [refusal] : confirmation ? [confirmation] : stores.map((store) =>
      createFileDialog(id, doc, store, state.create?.[store.key ?? "host"] ?? [], active))
      .filter((node): node is UiNode => node !== null),
  };
}

function ownState(state: Partial<ModuleState>): Partial<ModuleState> {
  // Details is always the device's own management view and excludes linked cards.
  return {
    ...state,
    ...(state.script ? { script: { ...state.script, linked: undefined } } : {}),
    toggles: state.toggles?.filter((toggle) => toggle.field !== "link_lock"),
  };
}

function workspaceTabs(
  id: string,
  doc: DocumentIdentity,
  state: Partial<ModuleState>,
  page: WorkspacePage,
  hasDetails: boolean,
  hasControls: boolean,
  hasPrograms: boolean,
  hasNetwork: boolean,
  hasLogs: boolean,
): UiNode {
  const memory = id;
  const options = [
    ...(hasDetails ? [{ key: "details", label: tfs("ui.workspace.details") }] : []),
    ...(hasControls ? [{ key: "controls", label: tfs("ui.workspace.controls") }] : []),
    ...(hasPrograms ? [{ key: "programs", label: tfs("ui.workspace.programs", { count: state.program_slots?.length ?? 0 }) }] : []),
    { key: "files", label: tfs("ui.workspace.files", { count: storageCount(state) }) },
    ...(hasNetwork ? [{ key: "network", label: tfs("ui.workspace.network") }] : []),
    ...(hasLogs ? [{ key: "logs", label: tfs("ui.workspace.logs") }] : []),
  ];
  const tabs = Tabs(`${id}/workspace-tabs`, options.map((tab) => {
    const eventId = `${id}/workspace/${tab.key}`;
    return {
      ...tab,
      selected: tab.key === page,
      event: bind(eventId, tab.key === page ? () => undefined : (event) => {
        const action = readerPageAction(id, doc, state, page, tab.key as WorkspacePage);
        const guarded = localGuard(id, () => selected.set(memory, tab.key as WorkspacePage))(event);
        return guarded ?? action;
      }),
    };
  }), { cls: ["workspace-tabs"] });
  return {
    ...tabs,
    children: tabs.children?.map((child, index) => {
      const key = options[index]?.key ?? "files";
      const isSelected = key === page;
      return {
        ...child,
        id: `${id}/workspace/${key}`,
        class: [...(child.class ?? []), "workspace-tab", ...(isSelected ? ["workspace-tab-active"] : [])],
      };
    }),
  };
}

function readerPageAction(
  id: string,
  doc: DocumentIdentity,
  state: Partial<ModuleState>,
  from: WorkspacePage,
  to: WorkspacePage,
) {
  const open = state.open;
  if (!open) return undefined;
  const current = currentBuffer(id);
  if (from === "files" && to !== "files" && current?.sourceView !== true) {
    return documentAction(doc, "toggle", {
      field: "file_reader_release",
      option: fileOption(open),
    });
  }
  if (from !== "files" && to === "files" && current?.sourceView !== true && !current?.dirty) {
    return documentAction(doc, "toggle", {
      field: "file_open",
      option: fileOption(open),
    });
  }
  return undefined;
}

/** Add a Files source submit only after its editor has mounted this tree. */
function attachSourceSubmit(nodes: UiNode[], id: string, submitBody: string | undefined): UiNode[] {
  if (!submitBody) return nodes;
  return nodes.map((node) => attachSourceSubmitNode(node, id, submitBody));
}

function attachSourceSubmitNode(node: UiNode, id: string, submitBody: string): UiNode {
  const workspaceTab = node.id?.startsWith(`${id}/workspace/`) && node.id !== `${id}/workspace/files`;
  const programOpen = node.id?.startsWith(`${id}/program-summary/`) && node.id.endsWith("/open");
  const target = node.id === `${id}/toggle/link_lock/switch` || workspaceTab || programOpen;
  const children = node.children?.map((child) => attachSourceSubmitNode(child, id, submitBody));
  return {
    ...node,
    ...(target ? { submit: submitBody } : {}),
    ...(children ? { children } : {}),
  };
}

function storageCount(state: Partial<ModuleState>): number {
  const stores = state.stores ?? [];
  if (stores.length) return stores.reduce((total, store) => total + Math.max(0, store.count), 0);
  return state.files?.length ?? 0;
}

/** A plain desktop: its own store on the left, the disk on the right,
 *  each file copying across to the other. */
function plainSides(id: string, doc: DocumentIdentity, state: Partial<ModuleState>, active: boolean): (Side | null)[] {
  const host = state.stores?.find((row) => row.key === "host");
  const media = state.stores?.find((row) => row.key === "media");
  const side = (store: StoreRow | undefined, other: StoreRow | undefined): Side | null => store
    ? { key: store.key ?? "host", node: drivePane(id, doc, state, store, active, other ? plainCopy(other) : undefined) }
    : null;
  return [side(host, media), side(media, host)];
}

/** A contact: the target's side, then the tool's. Both shown drives are
 *  settled first, because each file copies into the one across from it. */
function contactSides(id: string, doc: DocumentIdentity, state: Partial<ModuleState>, toolName: string,
  device: string, active: boolean): (Side | null)[] {
  const target = shownDrive(id, state, "target");
  const tool = shownDrive(id, state, "tool");
  const names: Record<Owner, string> = { tool: toolName, target: device };
  const copyTo = (other: Shown | null): CopyTarget | undefined => other?.store ? {
    store: other.store, suffix: `copy-${other.store.key}`,
    label: tfs("ui.files.copy_to_other", { drive: tfs(driveLetter(other.store.drive)), name: names[other.owner] }),
  } : undefined;
  return [
    target ? contactSide(id, doc, state, target, copyTo(tool), active) : null,
    tool ? contactSide(id, doc, state, tool, copyTo(target), active) : null,
  ];
}

function shownDrive(id: string, state: Partial<ModuleState>, owner: Owner): Shown | null {
  const mine = (state.stores ?? []).filter((store) => store.owner === owner);
  if (!mine.length) return null;
  const slot = owner === "tool" ? state.tool_media_slot : state.media_slot;
  const drives = ["host", ...(slot || mine.some((store) => store.drive === "media") ? ["media"] : [])];
  const remembered = shown.get(`${id}/${owner}`) ?? "";
  const selected = drives.includes(remembered) ? remembered : "host";
  return { owner, drives, selected, store: mine.find((row) => row.drive === selected) };
}

/** One owner's side of a contact: an A:/B: switch over the drive it shows. */
function contactSide(id: string, doc: DocumentIdentity, state: Partial<ModuleState>, side: Shown,
  copy: CopyTarget | undefined, active: boolean): Side {
  const { owner, drives, selected, store } = side;
  const key = `${id}/side/${owner}`;
  const switcher = Stack(`${key}/drives`, drives.map((drive) => press(
    `${key}/show/${owner === "tool" ? "tool_" : ""}${drive}`, tfs(driveLetter(drive)),
    () => { shown.set(`${id}/${owner}`, drive); return undefined; },
    { variant: drive === selected ? "selected" : "default" },
  )), { gap: 4, align: "center", cls: ["workspace-frame"] });
  return { key: owner, node: column(key, [
    switcher,
    store ? drivePane(id, doc, state, store, active, copy)
      : text(`${key}/no-disk`, tfs("ui.workspace.no_disk"), ["hint", "workspace-frame"]),
  ], { style: { height: "100%" } }) };
}
