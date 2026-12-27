// Security camera monitoring document (content/lib/security/camera_console.luau).
// Embedded consoles (`max_panes = 9`, `allow_fullscreen = true`) support a
// customizable multi-pane grid and Control / Networking / Logs tabs. Laptop
// `camera_monitor.app` clients (`max_panes = 1`, `allow_fullscreen = false`)
// stay strictly single-camera.
import type { UiNode } from "@lunatic/ui";
import { Viewport, cameraFrameAction } from "@lunatic/ui";
import type {
  CameraMonitorPane,
  CameraMonitorState,
  DocumentIdentity,
  HelmState,
  IntakeState,
  PanelDocument,
} from "../document-model";
import type { GameplayView } from "../model";
import { documentAction, scriptAction } from "../document-action";
import {
  defaultAuditActionLabel,
  embeddedLogsTab,
  embeddedNetworkTab,
  embeddedTabs,
  type EmbeddedSystemFields,
} from "../documents-embedded";
import { isStaleRemoteKey } from "../hud-scope";
import { monitorSpeech } from "../voice";
import { column, press, row, select, some, text, type Choice } from "../view";
import * as S from "../strings";

interface PaneCrop {
  left: number;
  right: number;
}

interface MonitorLocalState {
  crops: Map<number, PaneCrop>;
}

interface PanePreset {
  key: "1x1" | "2x2" | "3x2" | "3x3";
  panes: number;
}

const CROP_STEP = 0.05;
const MAX_TOTAL_CROP = 0.85;
const MAX_EMBEDDED_PANES = 9;
const PANE_PRESETS: readonly PanePreset[] = [
  { key: "1x1", panes: 1 },
  { key: "2x2", panes: 4 },
  { key: "3x2", panes: 6 },
  { key: "3x3", panes: 9 },
];

const localState = new Map<string, MonitorLocalState>();

function getLocal(docKey: string): MonitorLocalState {
  let state = localState.get(docKey);
  if (!state) {
    state = { crops: new Map() };
    localState.set(docKey, state);
  }
  return state;
}

function getCrop(docKey: string, paneId: number): PaneCrop {
  const local = getLocal(docKey);
  let crop = local.crops.get(paneId);
  if (!crop) {
    crop = { left: 0, right: 0 };
    local.crops.set(paneId, crop);
  }
  return crop;
}

function clampCrop(left: number, right: number): PaneCrop {
  const round = (v: number) => Math.round(v * 100) / 100;
  let nextLeft = Math.max(0, Math.min(MAX_TOTAL_CROP, round(left)));
  let nextRight = Math.max(0, Math.min(MAX_TOTAL_CROP, round(right)));
  if (nextLeft + nextRight > MAX_TOTAL_CROP) {
    const excess = round(nextLeft + nextRight - MAX_TOTAL_CROP);
    if (nextLeft >= nextRight) nextLeft = Math.max(0, round(nextLeft - excess));
    else nextRight = Math.max(0, round(nextRight - excess));
  }
  return { left: nextLeft, right: nextRight };
}

/** Forget guest-local camera monitor crop state for closed documents. */
export function retainCameraMonitorState(open: DocumentIdentity[], prefix = "doc"): void {
  const scopePrefix = `${prefix}/`;
  const live = new Set(open.map((doc) => `${prefix}/${doc.id}/${doc.generation}`));
  for (const key of localState.keys()) {
    if (key.startsWith(scopePrefix) && !live.has(key)) localState.delete(key);
  }
}

/** Drop remote camera monitor local state outside the active remote camera. */
export function sweepRemoteCameraMonitorState(activePrefix: string | null): void {
  for (const key of localState.keys()) {
    if (isStaleRemoteKey(key, activePrefix)) localState.delete(key);
  }
}

/** Collect every watch-camera key an open document draws in its own body. */
export function claimedCameraKeys(
  view: GameplayView,
  panelDocuments?: readonly PanelDocument[],
): Set<string> {
  const claimed = new Set<string>();
  for (const doc of panelDocuments ?? Object.values(view.documents ?? {})) {
    const state = doc.state as { document?: unknown; data?: unknown } | undefined;
    if (!state || state.document !== "script") continue;
    const instrument = state.data as HelmState | IntakeState | undefined;
    if ((instrument?.kind === "helm" || instrument?.kind === "intake") && instrument.camera) {
      claimed.add(instrument.camera);
    }
    const data = state.data as CameraMonitorState | undefined;
    if (!data || data.kind !== "camera_monitor" || !Array.isArray(data.panes)) continue;
    for (const pane of data.panes) {
      if (pane && typeof pane.key === "string" && pane.key.length > 0) {
        claimed.add(pane.key);
      }
    }
  }
  return claimed;
}

function columnsFor(count: number): number {
  return count <= 1 ? 1 : count <= 4 ? 2 : 3;
}

function switchChips(
  paneNodeId: string,
  doc: DocumentIdentity,
  pane: CameraMonitorPane,
  active: boolean,
): UiNode {
  const items: { key: "color" | "sound" | "visible_chat" | "inspect" | "context_menu"; label: string; on: boolean }[] = [
    { key: "color", label: S.tfs("ui.camera.switch_color"), on: pane.color === true },
    { key: "sound", label: S.tfs("ui.camera.switch_sound"), on: pane.sound === true },
    { key: "visible_chat", label: S.tfs("ui.camera.switch_chat"), on: pane.visible_chat === true },
    { key: "inspect", label: S.tfs("ui.camera.switch_inspect"), on: pane.inspect === true },
    { key: "context_menu", label: S.tfs("ui.camera.switch_menu"), on: pane.context_menu === true },
  ];
  return row(
    `${paneNodeId}/switches`,
    items.map((item) =>
      press(
        `${paneNodeId}/switch/${item.key}`,
        item.label,
        scriptAction(doc, "toggle_switch", `${pane.pane_id}:${item.key}`),
        {
          variant: item.on ? "selected" : "ghost",
          cls: ["cam-chip"],
          disabled: !active,
        },
      ),
    ),
    { cls: ["cam-controls-row"] },
  );
}

function framingBar(
  docKey: string,
  paneNodeId: string,
  pane: CameraMonitorPane,
  crop: PaneCrop,
  active: boolean,
): UiNode {
  const disabled = !active || !pane.online;
  const adjustCrop = (dl: number, dr: number) => () => {
    const current = getCrop(docKey, pane.pane_id);
    getLocal(docKey).crops.set(pane.pane_id, clampCrop(current.left + dl, current.right + dr));
    return undefined;
  };
  return row(
    `${paneNodeId}/framing`,
    [
      press(`${paneNodeId}/zoom-out`, S.tfs("ui.camera.zoom_out"), cameraFrameAction(pane.key, "zoom_out"), {
        variant: "ghost", cls: ["cam-chip"], disabled,
      }),
      press(`${paneNodeId}/zoom-in`, S.tfs("ui.camera.zoom_in"), cameraFrameAction(pane.key, "zoom_in"), {
        variant: "ghost", cls: ["cam-chip"], disabled,
      }),
      press(`${paneNodeId}/zoom-fit`, S.tfs("ui.camera.zoom_fit"), cameraFrameAction(pane.key, "zoom_fit"), {
        variant: "ghost", cls: ["cam-chip"], disabled,
      }),
      press(`${paneNodeId}/pan-left`, S.tfs("ui.camera.pan_left"), cameraFrameAction(pane.key, "pan", { dx: -1, dy: 0 }), {
        variant: "ghost", cls: ["cam-chip"], disabled,
      }),
      press(`${paneNodeId}/pan-up`, S.tfs("ui.camera.pan_up"), cameraFrameAction(pane.key, "pan", { dx: 0, dy: -1 }), {
        variant: "ghost", cls: ["cam-chip"], disabled,
      }),
      press(`${paneNodeId}/pan-down`, S.tfs("ui.camera.pan_down"), cameraFrameAction(pane.key, "pan", { dx: 0, dy: 1 }), {
        variant: "ghost", cls: ["cam-chip"], disabled,
      }),
      press(`${paneNodeId}/pan-right`, S.tfs("ui.camera.pan_right"), cameraFrameAction(pane.key, "pan", { dx: 1, dy: 0 }), {
        variant: "ghost", cls: ["cam-chip"], disabled,
      }),
      press(`${paneNodeId}/crop-l-dec`, S.tfs("ui.camera.crop_left_dec"), adjustCrop(-CROP_STEP, 0), {
        variant: "ghost", cls: ["cam-chip"], disabled: !active || crop.left <= 0,
      }),
      press(`${paneNodeId}/crop-l-inc`, S.tfs("ui.camera.crop_left_inc"), adjustCrop(CROP_STEP, 0), {
        variant: "ghost", cls: ["cam-chip"], disabled: !active || crop.left + crop.right >= MAX_TOTAL_CROP,
      }),
      press(`${paneNodeId}/crop-r-dec`, S.tfs("ui.camera.crop_right_dec"), adjustCrop(0, -CROP_STEP), {
        variant: "ghost", cls: ["cam-chip"], disabled: !active || crop.right <= 0,
      }),
      press(`${paneNodeId}/crop-r-inc`, S.tfs("ui.camera.crop_right_inc"), adjustCrop(0, CROP_STEP), {
        variant: "ghost", cls: ["cam-chip"], disabled: !active || crop.left + crop.right >= MAX_TOTAL_CROP,
      }),
      press(
        `${paneNodeId}/reset`,
        S.tfs("ui.camera.reset"),
        () => {
          getLocal(docKey).crops.set(pane.pane_id, { left: 0, right: 0 });
          return cameraFrameAction(pane.key, "reset");
        },
        { variant: "ghost", cls: ["cam-chip"], disabled: !active },
      ),
    ],
    { cls: ["cam-controls-row"] },
  );
}

function renderPane(
  docKey: string,
  doc: DocumentIdentity,
  pane: CameraMonitorPane,
  choices: Choice[],
  speech: (watch: string) => UiNode[],
  canRemove: boolean,
  active: boolean,
): UiNode {
  const paneNodeId = `${docKey}/pane/${pane.pane_id}`;
  const crop = getCrop(docKey, pane.pane_id);
  const visible = 1 - crop.left - crop.right;
  const spanCls = visible <= 0.375
    ? "cam-span-25"
    : visible <= 0.625
      ? "cam-span-50"
      : visible <= 0.875
        ? "cam-span-75"
        : null;
  const label = pane.label || S.tfs("ui.camera.no_feed");
  return column(
    paneNodeId,
    [
      row(
        `${paneNodeId}/head`,
        some(
          select(
            `${paneNodeId}/select`,
            pane.mac ?? "",
            choices,
            (nextMac) => {
              const event = scriptAction(doc, "select_camera", `${pane.pane_id}:${nextMac}`);
              return event;
            },
            {
              label: S.tfs("ui.camera.select_label"),
              cls: ["grow"],
              disabled: !active,
            },
          ),
          canRemove
            ? press(
                `${paneNodeId}/remove`,
                S.CLOSE_MARK,
                scriptAction(doc, "remove_pane", String(pane.pane_id)),
                { variant: "ghost", cls: ["cam-chip"], disabled: !active },
              )
            : null,
        ),
        { cls: ["cam-pane-head"] },
      ),
      column(
        `${paneNodeId}/viewport-wrap`,
        [
          Viewport({
            id: `${paneNodeId}/viewport`,
            camera: pane.key,
            label,
            fit: true,
            ...(crop.left > 0 ? { cropLeft: crop.left } : {}),
            ...(crop.right > 0 ? { cropRight: crop.right } : {}),
            style: { width: "100%", height: "100%" },
          }),
          ...speech(pane.key),
        ],
        { cls: ["cam-viewport-frame", "grow"] },
      ),
      framingBar(docKey, paneNodeId, pane, crop, active),
      switchChips(paneNodeId, doc, pane, active),
    ],
    {
      cls: spanCls ? ["cam-pane", spanCls] : ["cam-pane"],
    },
  );
}

function controlBody(
  docKey: string,
  doc: DocumentIdentity,
  state: CameraMonitorState,
  view: GameplayView,
  isEmbedded: boolean,
  active: boolean,
): UiNode[] {
  const rawPanes = Array.isArray(state.panes) ? state.panes : [];
  const maxPanes = isEmbedded
    ? Math.min(MAX_EMBEDDED_PANES, typeof state.max_panes === "number" ? state.max_panes : MAX_EMBEDDED_PANES)
    : 1;
  const panes = rawPanes.slice(0, maxPanes);
  if (panes.length === 0) {
    return [text(`${docKey}/empty`, S.tfs("ui.camera.no_feed"), ["hint"])];
  }
  const options = Array.isArray(state.cameras) ? state.cameras : [];
  const choices: Choice[] = [
    { value: "", text: S.tfs("ui.camera.select_none") },
    ...options.map((cam) => ({ value: cam.mac, text: cam.name })),
  ];
  const speech = monitorSpeech(view.state.speech, panes);
  const cols = isEmbedded ? columnsFor(panes.length) : 1;
  const rows: UiNode[] = [];
  for (let i = 0; i < panes.length; i += cols) {
    const slice = panes.slice(i, i + cols);
    rows.push(
      row(
        `${docKey}/grid-row/${Math.floor(i / cols)}`,
        slice.map((pane) =>
          renderPane(
            docKey,
            doc,
            pane,
            choices,
            speech,
            isEmbedded && panes.length > 1,
            active,
          ),
        ),
        { cls: ["cam-grid-row", "grow"] },
      ),
    );
  }
  return [column(`${docKey}/grid`, rows, { cls: ["cam-grid", "grow"] })];
}

function cameraAuditAction(action: string, detail?: string | null): string {
  if (action === "select_camera") return S.tfs("ui.camera.audit_select", { value: detail ?? "" });
  if (action === "toggle_switch") return S.tfs("ui.camera.audit_toggle", { value: detail ?? "" });
  if (action === "add_pane") return S.tfs("ui.camera.audit_add_pane");
  if (action === "remove_pane") return S.tfs("ui.camera.audit_remove_pane");
  if (action === "set_panes") return S.tfs("ui.camera.audit_set_panes", { value: detail ?? "" });
  if (action === "disconnect_client") return S.tfs("ui.camera.audit_disconnect", { value: detail ?? "" });
  return defaultAuditActionLabel(action, detail);
}

/** Build toolbar and body for both embedded `security_camera_console` and laptop `camera_monitor.app`. */
export function cameraMonitorParts(
  docKey: string,
  doc: DocumentIdentity,
  state: CameraMonitorState,
  view: GameplayView,
  active: boolean,
): { toolbar: UiNode[]; body: UiNode[] } {
  const isEmbedded = state.source_mode !== "remote_app" && (state.max_panes ?? 1) > 1;
  const embedded: EmbeddedSystemFields = state;
  const tabs = embeddedTabs(docKey, doc, embedded, {
    showNetwork: true,
    showLogs: embedded.privileged === true || Array.isArray(embedded.history),
  });
  const rawPanes = Array.isArray(state.panes) ? state.panes : [];
  const maxPanes = isEmbedded
    ? Math.min(MAX_EMBEDDED_PANES, typeof state.max_panes === "number" ? state.max_panes : MAX_EMBEDDED_PANES)
    : 1;
  const panes = rawPanes.slice(0, maxPanes);
  const toolbar: UiNode[] = [tabs.bar];
  if (isEmbedded && tabs.tab === "control") {
    const presets = PANE_PRESETS.filter((preset) => preset.panes <= maxPanes);
    toolbar.push(
      row(
        `${docKey}/layout-presets`,
        presets.map((preset) =>
          press(
            `${docKey}/layout/${preset.key}`,
            S.tfs(`ui.camera.layout_${preset.key}`),
            scriptAction(doc, "set_panes", String(preset.panes)),
            {
              variant: panes.length === preset.panes ? "selected" : "ghost",
              cls: ["cam-chip"],
              disabled: !active,
            },
          ),
        ),
        { cls: ["cam-controls-row"] },
      ),
      press(
        `${docKey}/add-pane`,
        S.tfs("ui.camera.add_pane"),
        documentAction(doc, "add_pane", {}),
        { variant: "primary", cls: ["cam-chip"], disabled: !active || panes.length >= maxPanes },
      ),
    );
  }
  let body: UiNode[];
  if (tabs.tab === "network") {
    body = [embeddedNetworkTab(docKey, doc, embedded, active)];
  } else if (tabs.tab === "logs") {
    body = [embeddedLogsTab(docKey, embedded, { actionLabel: cameraAuditAction })];
  } else {
    body = controlBody(docKey, doc, state, view, isEmbedded, active);
  }
  return {
    toolbar,
    body,
  };
}
