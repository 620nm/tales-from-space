// Two coordinated regions keep communication and body controls clear of
// each other; host windows contain expandable documents and storage.
import type { ClientReport, GuestUi, Json, UiNode } from "@lunatic/ui";
import { Pane, Stack, clientReport, recentLines } from "@lunatic/ui";
import type { GameplayView } from "./model";
import type { PanelDocument } from "./document-model";
import {
  MAIN_HUD_SCOPE,
  documentPrefix,
  id as scopeId,
  remoteHudScope,
  sweepHudCaches,
  type HudScope,
} from "./hud-scope";
import { begin, column, event, panel, row, some, text, type Command } from "./view";
import {
  STAFF_MARK, STATUS_DELAYED, STATUS_FROZEN, STATUS_HELD, STATUS_LOADING_WAIT,
  statusLoading, statusLoadingFailed, tfs,
} from "./strings";
import { crewPanels, joinOnView } from "./lobby";
import { draftOnView } from "./lobby-character";
import { cameraViews } from "./cameras/watch";
import { chatPanel } from "./chat";
import { inspectionPanels } from "./inspect";
import { worldOverlays } from "./world-overlays";
import { inventory, shortcut, targetMeta, wornGroups } from "./inventory";
import { bodyTarget } from "./doll";
import { HUD_CONTROLS_ANCHOR, closeStorage, presentInventory, storageRegion } from "./inventory-storage";
import { pollContinuation } from "./files";
import { documents, sweepRemoteDocumentState } from "./documents";
import { tilingShortcut } from "./documents/tiling";
import { finishPaperPreviews } from "./writing-text";
import { claimedCameraKeys } from "./documents/camera-monitor";
import { openRemoteDesktopCamera } from "./documents-desktop";
import { openRemoteCockpitCamera } from "./documents/cockpit";
import { hudControls } from "./actions";
import { contactOnView, contactPanel } from "./contact/actions";
import { worldHoldModal } from "./pause/modal";
import {
  stationAiDocumentFor,
  stationAiPanel,
  stationAiRemoteContext,
  stationAiWatchFeed,
  stationAiViewport,
  STATION_AI_WATCH_CAMERA,
  type StationAiPanelContext,
  type StationAiRemoteContext,
} from "./documents/station-ai";

/** World art still loading: file counts, or a plain failed-and-retrying
 *  line (the loader retries by itself, so there is no press). Gone once
 *  the client reports ready, and absent outside a world (`assets` null). */
function loadingNote(report: ClientReport | null): UiNode | null {
  const assets = report?.presentation.assets;
  if (!assets || assets.ready) return null;
  if (assets.failed)
    return text("status-loading", statusLoadingFailed(assets.done, assets.total),
      ["statusnote", "statusnote-failed"]);
  return text("status-loading",
    assets.total ? statusLoading(assets.done, assets.total) : STATUS_LOADING_WAIT, ["statusnote"]);
}

/** Where this body is and who it is, a staff mark, this session's hold,
 *  and the last few refusals and faults the client reported: lettering
 *  over the station, no pane. A line keys on its seq and the host clock
 *  retires it; nothing here keeps time. */
function statusCluster(view: GameplayView, scope: HudScope = MAIN_HUD_SCOPE): UiNode | null {
  const place = (view.state as { location?: { name?: string } }).location?.name;
  const report = scope.inViewport ? null : clientReport(view as unknown as Json);
  const where = some(
    scope.inViewport
      ? text(scopeId(scope, "status-remote"), tfs("ui.remote.active_badge"), ["statusmark", "remote-link-badge"])
      : null,
    view.state.staff_view ? text(scopeId(scope, "status-staff"), STAFF_MARK, ["statusmark"]) : null,
    view.body && place
      ? Stack(scopeId(scope, "status-place"), [
          panel(scopeId(scope, "status-dot"), [], { cls: ["statusdot"] }),
          text(scopeId(scope, "status-place/name"), place),
        ], { cls: ["hudgroup"], gap: 8, align: "center" })
      : null,
    view.body ? text(scopeId(scope, "identity"), view.state.identity?.name ?? "", ["statusname"]) : null,
  );
  const worldHoldActive = Boolean(report?.world_hold?.active);
  const hold = report?.hold.frozen ? STATUS_FROZEN : report?.hold.control_held ? STATUS_HELD : null;
  const note = hold
    ? text(scopeId(scope, "status-hold"), hold, ["statusnote", "statusnote-hold"])
    : !worldHoldActive && report?.connection.delayed
      ? text(scopeId(scope, "status-hold"), STATUS_DELAYED, ["statusnote"])
      : null;
  const lines = report ? recentLines(report, 3, ["refused", "fault"]).reverse() : [];
  const rows = some(
    where.length ? row(scopeId(scope, "status-where"), where, { cls: ["hudgroup", "statusline"] }) : null,
    note,
    loadingNote(report),
    ...lines.map((line): UiNode => ({
      ...text(scopeId(scope, `status-line/${line.seq}`), line.text,
        line.kind === "refused" ? ["statusnote", "statusnote-refused"] : ["statusnote"]),
      expires: 4000,
    })),
  );
  if (!rows.length) return null;
  return column(scopeId(scope, "status"), rows, {
    cls: ["hudgroup", "statusline", "statuscluster"],
    style: scope.inViewport
      ? { position: "absolute", right: 10, top: 10 }
      : { position: "absolute", right: 14, top: 14 },
  });
}

/** Renders the complete gameplay HUD for either the main view or an
 *  embedded interactive remote viewport. */
export function renderGameplayHud(
  view: GameplayView,
  scope: HudScope = MAIN_HUD_SCOPE,
  panelDocuments?: readonly PanelDocument[],
): UiNode[] {
  const remote = scope.inViewport;
  const presentation = view.body && view.state.inventory
    ? presentInventory(view.state.inventory, scope)
    : undefined;
  const comms = column(scopeId(scope, "hud-comms"), [
    ...inspectionPanels(view, scope),
    ...some(remote ? null : contactPanel(view)),
    ...chatPanel(view, remote ? { layout: "hud" } : {}, scope),
  ], {
    cls: ["hudgroup", "hud-comms", ...(remote ? ["remote-hud-comms"] : [])],
    style: remote
      ? { position: "absolute", left: 10, top: 10, bottom: 10, width: "31%", minWidth: 260, maxWidth: 360 }
      : { position: "absolute", left: 12, top: 18, bottom: 12, width: "32%", minWidth: 320, maxWidth: 420 },
  });
  const controls = hudControls(view, scope, panelDocuments);
  return [
    comms,
    column(scopeId(scope, HUD_CONTROLS_ANCHOR), [
      ...controls.nodes,
      row(scopeId(scope, "hud-controls"), some(
        ...wornGroups(view, presentation),
        inventory(view, presentation),
        Stack(scopeId(scope, "target-block"), some(
          bodyTarget(view, {}, scope, panelDocuments),
          controls.afterlife ? null : targetMeta(view, scope),
        ), { cls: ["hudgroup"], gap: 8, align: "center" }),
      ), { cls: ["hudgroup", "hud-controls"] }),
    ], {
      cls: ["hudgroup", "hud-controls-region"],
      style: remote
        ? { position: "absolute", left: "37%", right: 10, bottom: 10 }
        : { position: "absolute", left: "35%", right: 12, bottom: 12 },
    }),
    ...some(presentation
      ? storageRegion(view, {}, presentation)
      : (closeStorage(scope), null), statusCluster(view, scope)),
    ...worldOverlays(view, scope),
  ];
}

function liveRemoteContext(
  view: GameplayView,
  stationAi?: StationAiPanelContext | null,
  panelDocuments?: readonly PanelDocument[],
): StationAiRemoteContext | null {
  if (view.state.round?.phase === "preparing" && !view.state.staff_view) return null;
  const documents = panelDocuments ?? Object.values(view.documents ?? {});
  const resolvedStationAi = stationAi === undefined ? stationAiDocumentFor(view, documents) : stationAi;
  if (resolvedStationAi?.data?.pilot) return stationAiRemoteContext(view, resolvedStationAi);
  const camera = openRemoteDesktopCamera(view, documents) ?? openRemoteCockpitCamera(view, documents);
  const remote = view.state?.remote;
  if (!camera || !remote || remote.active !== true || remote.camera !== camera) return null;
  return {
    scope: remoteHudScope(camera, remote.generation),
    camera,
    generation: remote.generation,
    remoteView: {
      body: remote.body,
      state: remote.state ?? {},
      documents: remote.documents ?? {},
      log: remote.log ?? [],
    },
  };
}

let remoteIdentity: string | undefined;
// A shortcut has no scoped node ID. Ignore it between handover and the new render.
let renderedRemote: string | undefined;

function sweepRemoteHud(scope?: HudScope): void {
  sweepHudCaches(scope);
  // Compare the full identity before polling, even if short document hashes collide.
  if (remoteIdentity !== scope?.scopeKey) {
    sweepRemoteDocumentState(null);
    remoteIdentity = scope?.scopeKey;
  }
}

function remotePollContinuation(remoteView: GameplayView, scope: HudScope): Command | undefined {
  const next = pollContinuation(
    Object.values(remoteView.documents ?? {}),
    documentPrefix(scope),
  );
  return next ? scope.wrap(next) : undefined;
}

const ui: GuestUi = {
  onView(raw) {
    const view = raw as unknown as GameplayView;
    const preparing = view.state.round?.phase === "preparing" && !view.state.staff_view;
    let panelDocuments = preparing ? undefined : Object.values(view.documents ?? {});
    const activeRemote = liveRemoteContext(view, undefined, panelDocuments);
    sweepRemoteHud(activeRemote?.scope);
    const contact = contactOnView(view);
    if (contact != null) return { action: contact };
    panelDocuments ??= Object.values(view.documents ?? {});
    return {
      action: pollContinuation(panelDocuments)
        ?? (activeRemote ? remotePollContinuation(activeRemote.remoteView, activeRemote.scope) : undefined)
        ?? joinOnView(view, panelDocuments)
        ?? draftOnView(view, panelDocuments),
    };
  },
  render(raw) {
    const view = raw as unknown as GameplayView;
    begin();
    const children: UiNode[] = [];
    // The board and the condition card are the only nodes in flow, so
    // the root's own centring puts them where a modal belongs.
    const panelDocuments = Object.values(view.documents ?? {});
    children.push(...crewPanels(view, panelDocuments));
    // Preparation owns the whole bounded surface. Keeping the gameplay HUD
    // out of this branch leaves the OOC and setup columns unobscured.
    if (view.state.round?.phase === "preparing" && !view.state.staff_view) {
      renderedRemote = undefined;
      sweepRemoteHud();
      const pauseOverlay = worldHoldModal(view);
      if (pauseOverlay) children.push(pauseOverlay);
      finishPaperPreviews();
      return Pane("gameplay", children, { cls: ["hud", "centered", "lobby-backdrop"] });
    }
    const stationAi = stationAiDocumentFor(view, panelDocuments);
    const stationAiPiloting = Boolean(stationAi?.data?.pilot);
    const activeRemote = liveRemoteContext(view, stationAi, panelDocuments);
    const remoteDocuments = activeRemote
      ? Object.values(activeRemote.remoteView.documents ?? {})
      : undefined;
    const renderRemoteHud = (remoteView: GameplayView, scope: HudScope): UiNode[] =>
      renderGameplayHud(remoteView, scope, remoteDocuments);
    sweepRemoteHud(activeRemote?.scope);
    renderedRemote = activeRemote?.scope.scopeKey;
    if (stationAiPiloting) {
      children.push(...stationAiViewport(stationAi, activeRemote, renderRemoteHud));
      if (activeRemote) children.push(...documents(activeRemote.remoteView, undefined, activeRemote.scope, remoteDocuments));
    } else {
      children.push(...renderGameplayHud(view, MAIN_HUD_SCOPE, panelDocuments));
      children.push(...documents(view, renderRemoteHud, MAIN_HUD_SCOPE, panelDocuments));
      if (activeRemote) children.push(...documents(activeRemote.remoteView, undefined, activeRemote.scope, remoteDocuments));
    }
    const stationAiWatch = stationAiWatchFeed(stationAi);
    const claimed = claimedCameraKeys(view, panelDocuments);
    if (stationAi) claimed.add(STATION_AI_WATCH_CAMERA);
    children.push(...cameraViews(view, claimed));
    if (stationAiWatch) children.push(stationAiWatch);
    const operatorPanel = stationAiPanel(view, stationAi);
    if (operatorPanel) children.push(operatorPanel);
    const pauseOverlay = worldHoldModal(view);
    if (pauseOverlay) children.push(pauseOverlay);
    finishPaperPreviews();
    return Pane("gameplay", children, { cls: ["hud", "centered"] });
  },
  onEvent(e, rawView) {
    const view = rawView as unknown as GameplayView;
    const panelDocuments = Object.values(view.documents ?? {});
    const stationAi = stationAiDocumentFor(view, panelDocuments);
    const activeRemote = liveRemoteContext(view, stationAi, panelDocuments);
    const stationAiPiloting = Boolean(stationAi?.data?.pilot);
    const activeDocs = activeRemote
      ? Object.values(activeRemote.remoteView.documents ?? {})
      : panelDocuments;
    const tiling = tilingShortcut(e.id, activeRemote?.remoteView ?? view, activeDocs);
    if (tiling.handled) {
      if (tiling.action && stationAiPiloting && !activeRemote) return { action: undefined };
      if (tiling.action && renderedRemote !== activeRemote?.scope.scopeKey) return { action: undefined };
      if (tiling.action) return { action: activeRemote ? activeRemote.scope.wrap(tiling.action) : tiling.action };
      return { action: undefined };
    }
    const binding = shortcut(e.id);
    if (!binding) return event(e, rawView);
    const command = typeof binding === "function" ? binding(activeRemote?.remoteView ?? view) : binding;
    if (command && stationAiPiloting && !activeRemote) return { action: undefined };
    if (command && renderedRemote !== activeRemote?.scope.scopeKey) return { action: undefined };
    if (command) return { action: activeRemote ? activeRemote.scope.wrap(command) : command };
    return event(e, rawView);
  },
};
export default ui;
