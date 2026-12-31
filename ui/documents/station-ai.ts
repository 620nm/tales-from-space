// The station AI's operator panel and its single live, interactive remote view.
import type { Json, StyleProps, UiLabel, UiNode, UnlockTreeState } from "@lunatic/ui";
import { Stack, Toolbar, Viewport, unlockFeedFromDocument } from "@lunatic/ui";
import type { DocumentIdentity, PanelDocument, ScriptState } from "../document-model";
import { scriptAction } from "../document-action";
import { renderLabel } from "../labels";
import { isCameraGeneration, isValidCameraKey, remoteHudScope, type HudScope } from "../hud-scope";
import type { GameplayView } from "../model";
import { tfs } from "../strings";
import { stationAiStyle } from "../theme/station-ai";
import { column, panel, press, row, screen, some, text } from "../view";
import { buildWiredUnlockTree } from "./research-console";

export type StationAiTab = "alerts" | "network" | "cameras" | "laws" | "research";
export const STATION_AI_WATCH_CAMERA = "station_ai.watch";

export interface StationAiDevice {
  mac: string;
  name: string;
  x?: number;
  y?: number;
  z?: number;
  area?: string | null;
  status: UiLabel;
  alert: boolean;
}

export interface StationAiOperation {
  id: string;
  label: UiLabel;
}

export interface StationAiFocus extends StationAiDevice {
  details: UiLabel[];
  actions: StationAiOperation[];
}

export interface StationAiCleared extends StationAiDevice {
  previous: UiLabel;
  report_tick: number | undefined;
}

export interface StationAiRepair {
  name: string;
  status: UiLabel;
  instruction: UiLabel;
  x: number;
  y: number;
  z: number;
  area?: string | null;
  distance: number;
  hand_action?: "apply" | "lift_bin";
}

export interface StationAiShell {
  id: string;
  name: string;
  x: number;
  y: number;
  z: number;
  area?: string | null;
  repair?: StationAiRepair;
}

export interface StationAiPilot {
  id: string;
  name: string;
  camera_key: string;
  repair?: StationAiRepair;
}

export interface StationAiProjection {
  kind: "station_ai";
  online: boolean;
  host?: string;
  minimized: boolean;
  count: number;
  faults: number;
  tab: StationAiTab;
  page: number;
  pages: number;
  devices: StationAiDevice[];
  cleared?: StationAiCleared;
  focus?: StationAiFocus;
  shells: StationAiShell[];
  pilot?: StationAiPilot;
  watching?: string;
  note?: UiLabel;
  palette?: Record<string, string>;
}

export interface StationAiPanelContext {
  document: PanelDocument;
  state: Partial<ScriptState>;
  data: StationAiProjection | null;
  active: boolean;
  offeredActions?: Set<string>;
}

export interface StationAiRemoteContext {
  camera: string;
  generation: number;
  remoteView: GameplayView;
  scope: HudScope;
}

export type RemoteHudRenderer = (view: GameplayView, scope: HudScope) => UiNode[];

let submittedReport: { id: string; operator: number } | undefined;
let aiTreeState: { docId: number; generation: number; state: UnlockTreeState } | undefined;

function currentAiTreeState(doc: DocumentIdentity): UnlockTreeState {
  if (aiTreeState && aiTreeState.docId === doc.id && aiTreeState.generation === doc.generation) {
    return aiTreeState.state;
  }
  return {};
}

function patchAiTreeState(doc: DocumentIdentity, patch: Partial<UnlockTreeState>): void {
  const prev = currentAiTreeState(doc);
  aiTreeState = { docId: doc.id, generation: doc.generation, state: { ...prev, ...patch } };
}

const TABS: readonly { id: StationAiTab; key: string }[] = [
  { id: "alerts", key: "ui.ai.tab.alerts" },
  { id: "network", key: "ui.ai.tab.network" },
  { id: "cameras", key: "ui.ai.tab.cameras" },
  { id: "laws", key: "ui.ai.tab.laws" },
  { id: "research", key: "ui.ai.tab.research" },
];

function record(value: unknown): Record<string, unknown> | null {
  return value !== null && typeof value === "object" && !Array.isArray(value)
    ? value as Record<string, unknown>
    : null;
}

function list(value: unknown): unknown[] | null {
  if (Array.isArray(value)) return value;
  const empty = record(value);
  return empty && Object.keys(empty).length === 0 ? [] : null;
}

function finite(value: unknown): value is number {
  return typeof value === "number" && Number.isFinite(value);
}

function uiLabel(value: unknown): value is UiLabel {
  const label = record(value);
  return label !== null && (typeof label.plain === "string" || record(label.keyed) !== null);
}

function stationAiDevice(value: unknown): StationAiDevice | null {
  const device = record(value);
  if (!device || typeof device.mac !== "string" || typeof device.name !== "string"
    || !uiLabel(device.status) || typeof device.alert !== "boolean") return null;
  if (device.x !== undefined && !finite(device.x)) return null;
  if (device.y !== undefined && !finite(device.y)) return null;
  if (device.z !== undefined && !finite(device.z)) return null;
  if (device.area !== undefined && device.area !== null && typeof device.area !== "string") return null;
  return device as unknown as StationAiDevice;
}

function stationAiRepair(value: unknown): StationAiRepair | undefined {
  const repair = record(value);
  if (!repair || typeof repair.name !== "string" || !uiLabel(repair.status)
    || !uiLabel(repair.instruction) || !finite(repair.x) || !finite(repair.y)
    || !finite(repair.z) || !finite(repair.distance)) return undefined;
  if (repair.area !== undefined && repair.area !== null && typeof repair.area !== "string") return undefined;
  const handAction = repair.hand_action === "apply" || repair.hand_action === "lift_bin"
    ? repair.hand_action
    : undefined;
  const area = typeof repair.area === "string" ? repair.area : undefined;
  return {
    name: repair.name,
    status: repair.status,
    instruction: repair.instruction,
    x: repair.x,
    y: repair.y,
    z: repair.z,
    ...(area !== undefined ? { area } : {}),
    distance: repair.distance,
    ...(handAction ? { hand_action: handAction } : {}),
  };
}

function stationAiFocus(value: unknown): StationAiFocus | undefined {
  const focus = record(value);
  if (!focus) return undefined;
  const device = stationAiDevice(focus);
  const details = list(focus.details);
  const actions = list(focus.actions);
  if (!device || !details || !actions) return undefined;
  const labels = details.filter(uiLabel);
  const operations: StationAiOperation[] = [];
  for (const candidate of actions) {
    const action = record(candidate);
    if (action && typeof action.id === "string" && uiLabel(action.label)) {
      operations.push({ id: action.id, label: action.label });
    }
  }
  if (labels.length !== details.length || operations.length !== actions.length) return undefined;
  return { ...device, details: labels, actions: operations };
}

function stationAiData(value: Json | undefined): StationAiProjection | null {
  const data = record(value);
  const tabs: readonly StationAiTab[] = ["alerts", "network", "cameras", "laws", "research"];
  if (!data || data.kind !== "station_ai" || typeof data.online !== "boolean"
    || typeof data.minimized !== "boolean" || !finite(data.count) || !finite(data.faults)
    || typeof data.tab !== "string" || !tabs.includes(data.tab as StationAiTab)
    || !finite(data.page) || !finite(data.pages)) return null;
  const deviceValues = list(data.devices);
  const shellValues = list(data.shells);
  if (!deviceValues || !shellValues) return null;
  const devices = deviceValues.map(stationAiDevice);
  if (devices.some((device) => device === null)) return null;
  let cleared: StationAiCleared | undefined;
  if (data.cleared !== undefined) {
    const candidate = stationAiDevice(data.cleared);
    const clearedData = record(data.cleared);
    if (!candidate || !clearedData || !uiLabel(clearedData.previous)) return null;
    const reportTick = clearedData.report_tick;
    cleared = {
      ...candidate,
      previous: clearedData.previous,
      report_tick: typeof reportTick === "number" && Number.isSafeInteger(reportTick) && reportTick >= 0
        ? reportTick : undefined,
    };
  }
  const shells: StationAiShell[] = [];
  for (const candidate of shellValues) {
    const shell = record(candidate);
    if (!shell || typeof shell.id !== "string" || typeof shell.name !== "string"
      || !finite(shell.x) || !finite(shell.y) || !finite(shell.z)) return null;
    if (shell.area !== undefined && shell.area !== null && typeof shell.area !== "string") return null;
    let repair: StationAiRepair | undefined;
    if (shell.repair !== undefined) {
      repair = stationAiRepair(shell.repair);
      if (!repair) return null;
    }
    const area = typeof shell.area === "string" ? shell.area : undefined;
    shells.push({
      id: shell.id,
      name: shell.name,
      x: shell.x,
      y: shell.y,
      z: shell.z,
      ...(area !== undefined ? { area } : {}),
      ...(repair ? { repair } : {}),
    });
  }
  let pilot: StationAiPilot | undefined;
  if (data.pilot !== undefined) {
    const candidate = record(data.pilot);
    if (!candidate || typeof candidate.id !== "string" || typeof candidate.name !== "string"
      || typeof candidate.camera_key !== "string") return null;
    const repair = candidate.repair === undefined ? undefined : stationAiRepair(candidate.repair);
    if (candidate.repair !== undefined && !repair) return null;
    pilot = {
      id: candidate.id,
      name: candidate.name,
      camera_key: candidate.camera_key,
      ...(repair ? { repair } : {}),
    };
  }
  if (data.host !== undefined && typeof data.host !== "string") return null;
  if (data.watching !== undefined && typeof data.watching !== "string") return null;
  if (data.note !== undefined && !uiLabel(data.note)) return null;
  let palette: Record<string, string> | undefined;
  if (data.palette !== undefined) {
    const rawPalette = record(data.palette);
    if (!rawPalette) return null;
    const cleaned: Record<string, string> = {};
    for (const [key, entry] of Object.entries(rawPalette)) {
      if (typeof entry === "string") cleaned[key] = entry;
    }
    if (Object.keys(cleaned).length > 0) palette = cleaned;
  }
  const focus = data.focus === undefined ? undefined : stationAiFocus(data.focus);
  return {
    kind: "station_ai",
    online: data.online,
    ...(typeof data.host === "string" ? { host: data.host } : {}),
    minimized: data.minimized,
    count: data.count,
    faults: data.faults,
    tab: data.tab as StationAiTab,
    page: data.page,
    pages: data.pages,
    devices: devices as StationAiDevice[],
    ...(cleared ? { cleared } : {}),
    ...(focus ? { focus } : {}),
    shells,
    ...(pilot ? { pilot } : {}),
    ...(typeof data.watching === "string" ? { watching: data.watching } : {}),
    ...(uiLabel(data.note) ? { note: data.note } : {}),
    ...(palette ? { palette } : {}),
  };
}

function stationAiKind(document: PanelDocument): boolean {
  const state = record(document.state);
  const data = record(state?.data);
  return state?.document === "script" && data?.kind === "station_ai";
}

export function isStationAiDocument(document: PanelDocument): boolean {
  return stationAiKind(document);
}

export function stationAiDocumentFor(
  view: GameplayView,
  panelDocuments?: readonly PanelDocument[],
): StationAiPanelContext | null {
  for (const document of panelDocuments ?? Object.values(view.documents ?? {})) {
    if (!stationAiKind(document)) continue;
    const state = document.state as Partial<ScriptState>;
    return {
      document,
      state,
      data: stationAiData(state.data),
      active: state.status === undefined || state.status >= 2,
    };
  }
  return null;
}

function locationText(
  area: string | null | undefined,
  x: number | undefined,
  y: number | undefined,
  z: number | undefined,
): string | null {
  if (typeof area === "string" && area.length > 0) return area;
  return finite(x) && finite(y) && finite(z)
    ? tfs("ui.ai.coordinates", { x, y, z })
    : null;
}

function stationAiClearedLine(cleared: StationAiCleared): string {
  const location = locationText(cleared.area, cleared.x, cleared.y, cleared.z) ?? cleared.mac;
  return tfs("ui.ai.cleared", {
    name: cleared.name,
    location,
    previous: renderLabel(cleared.previous),
    status: renderLabel(cleared.status),
  });
}

interface StationAiReport {
  document: number;
  generation: number;
  operator: number;
  id: string;
  line: string;
}

// The Common prefix counts toward MAX_SAY_LEN. Keep control, line break and
// direction overrides out of the single line the operator approves.
function canReadOnCommon(line: string): boolean {
  return line.length > 0 && line.trim() === line && Array.from(line).length < 200
    && !line.includes("lunatic/tfs:")
    && !/[;<>{}\u0000-\u001f\u007f-\u009f\u061c\u200b-\u200f\u2028-\u202e\u2060\u2066-\u2069\ud800-\udfff\ufeff]/u.test(line);
}

function stationAiReport(view: GameplayView, context: StationAiPanelContext): StationAiReport | undefined {
  const data = context.data;
  const cleared = data?.cleared;
  const operator = view.state.identity?.you;
  if (!context.active || !data?.online || data.minimized || data.pilot
    || view.body !== true || !finite(operator) || view.state.remote?.active
    || !cleared || cleared.alert || cleared.report_tick === undefined || !cleared.name.trim()
    || !finite(cleared.x) || !finite(cleared.y) || !finite(cleared.z)
    || !/^[A-Za-z0-9._:-]{1,64}$/.test(cleared.mac)) return undefined;
  const id = "ai/report/" + cleared.mac + "/" + cleared.report_tick;
  if (submittedReport?.id === id && submittedReport.operator === operator) return undefined;
  const line = stationAiClearedLine(cleared);
  if (!canReadOnCommon(line)) return undefined;
  return { document: context.document.id, generation: context.document.generation, operator, id, line };
}

// Recheck the currently disclosed row. A delayed click cannot retarget a
// later repair. Submission means a chat action, never proof of reception.
function reportStationAiClearance(eventId: string, expected: StationAiReport, rawView?: Json) {
  if (eventId !== expected.id || !record(rawView)) return undefined;
  const view = rawView as unknown as GameplayView;
  const context = stationAiDocumentFor(view);
  const current = context && stationAiReport(view, context);
  if (!current || current.id !== expected.id || current.line !== expected.line
    || current.operator !== expected.operator || current.document !== expected.document
    || current.generation !== expected.generation) return undefined;
  submittedReport = { id: current.id, operator: current.operator };
  return { kind: "say", text: ";" + current.line };
}

function offered(context: StationAiPanelContext, action: string): boolean {
  if (!context.offeredActions) {
    const offeredActions = new Set<string>();
    const actions: unknown = context.state.actions;
    if (Array.isArray(actions)) {
      for (const candidate of actions) {
        if (!candidate || typeof candidate !== "object") continue;
        const id = (candidate as { id?: unknown }).id;
        if (typeof id === "string") offeredActions.add(id);
      }
    }
    context.offeredActions = offeredActions;
  }
  return context.offeredActions.has(action);
}

function actionPress(
  id: string,
  caption: string,
  context: StationAiPanelContext,
  action: string,
  value = "",
  style?: StyleProps,
  variant: "default" | "ghost" | "primary" | "selected" = "default",
  extraDisabled = false,
): UiNode {
  return press(id, caption, scriptAction(context.document, action, value), {
    style,
    variant,
    disabled: extraDisabled || !context.active || !offered(context, action),
  });
}

function serviceChoice(operation: StationAiOperation): boolean {
  return /^pipe\.service\.\d+$/.test(operation.id);
}

function filterChoice(operation: StationAiOperation): boolean {
  return /^pipe\.filter\.(?:add|remove)\.[a-z0-9_-]+$/.test(operation.id);
}

function deviceLocation(id: string, device: StationAiDevice): UiNode | null {
  const location = locationText(device.area, device.x, device.y, device.z);
  return location !== null
    ? text(`${id}/location`, location, undefined, stationAiStyle.location)
    : null;
}

function deviceRow(context: StationAiPanelContext, device: StationAiDevice, index: number): UiNode {
  const data = context.data!;
  const id = `ai/device/${device.mac}`;
  const selected = data.focus?.mac === device.mac;
  return row(`ai/device-row/${index}`, [
    actionPress(id, device.name, context, "select", device.mac, stationAiStyle.deviceSelect, selected ? "selected" : "default"),
    column(`${id}/summary`, some(
      text(`${id}/status`, renderLabel(device.status), undefined, stationAiStyle.deviceStatus),
      deviceLocation(id, device),
    ), { style: stationAiStyle.deviceSummary }),
    ...some(device.alert ? text(`${id}/alert`, tfs("ui.ai.alert_badge"), undefined, stationAiStyle.alert) : null),
  ], { style: stationAiStyle.deviceRow });
}

function focusCard(context: StationAiPanelContext): UiNode | null {
  const focus = context.data?.focus;
  if (!focus) return null;
  const id = "ai/focus";
  const ordinary: StationAiOperation[] = [];
  const services: StationAiOperation[] = [];
  const filters: StationAiOperation[] = [];
  focus.actions.forEach((operation) => {
    if (serviceChoice(operation)) services.push(operation);
    else if (filterChoice(operation)) filters.push(operation);
    else ordinary.push(operation);
  });
  const operationNode = (operation: StationAiOperation, choice = false) => actionPress(
    `ai/do/${operation.id}`,
    renderLabel(operation.label),
    context,
    "operate",
    `${focus.mac}/${operation.id}`,
    choice ? stationAiStyle.choice : stationAiStyle.operation,
    operation.id.startsWith("pipe.filter.remove.") ? "selected" : "default",
  );
  return column(id, [
    row(`${id}/heading`, [
      text(`${id}/name`, focus.name, undefined, stationAiStyle.focusName),
      text(`${id}/address`, focus.mac, undefined, stationAiStyle.address),
    ], { style: stationAiStyle.focusHeading }),
    row(`${id}/condition`, some(
      text(`${id}/status`, renderLabel(focus.status), undefined, stationAiStyle.detail),
      deviceLocation(id, focus),
    ), { style: stationAiStyle.focusHeading }),
    ...focus.details.map((detail, index) => text(`${id}/detail/${index}`, renderLabel(detail), undefined, stationAiStyle.detail)),
    ...some(focus.actions.length > 1
      ? text(`${id}/operations-title`, tfs("ui.ai.operations"), undefined, stationAiStyle.sectionTitle)
      : null),
    ...ordinary.map((operation) => operationNode(operation)),
    ...(services.length
      ? [Stack(`${id}/service`, services.map((operation) => operationNode(operation, true)), { gap: 4, wrap: true })]
      : []),
    ...(filters.length
      ? [Stack(`${id}/filters`, filters.map((operation) => operationNode(operation, true)), { gap: 4, wrap: true })]
      : []),
  ], { style: stationAiStyle.focus });
}

function shellRows(context: StationAiPanelContext): UiNode[] {
  const shells = context.data?.shells ?? [];
  if (!shells.length) return [text("ai/shells/empty", tfs("ui.ai.shells_empty"), undefined, stationAiStyle.empty)];
  let shortestDistance = Number.POSITIVE_INFINITY;
  let longestDistance = Number.NEGATIVE_INFINITY;
  for (const shell of shells) {
    const distance = shell.repair?.distance;
    if (distance !== undefined) {
      shortestDistance = Math.min(shortestDistance, distance);
      longestDistance = Math.max(longestDistance, distance);
    }
  }
  const hasDifferentDistances = longestDistance > shortestDistance;
  return shells.map((shell, index) => row(`ai/shell/${index}`, [
    column(`ai/shell/${index}/summary`, [
      text(`ai/shell/${index}/name`, hasDifferentDistances && shell.repair?.distance === shortestDistance
        ? tfs("ui.ai.shell_closest_repair", { name: shell.name })
        : shell.name, undefined, stationAiStyle.shellName),
      text(`ai/shell/${index}/location`,
        locationText(shell.area, shell.x, shell.y, shell.z) ?? tfs("ui.ai.coordinates", { x: shell.x, y: shell.y, z: shell.z }),
        undefined, stationAiStyle.location),
      ...(shell.repair ? [
        text(`ai/shell/${index}/repair`, tfs(shell.repair.distance === 1
          ? "ui.ai.shell_repair_singular"
          : "ui.ai.shell_repair_plural", {
          name: shell.repair.name,
          distance: shell.repair.distance,
          status: renderLabel(shell.repair.status),
        }), undefined, stationAiStyle.shellRepair),
        text(`ai/shell/${index}/repair/location`,
          locationText(shell.repair.area, shell.repair.x, shell.repair.y, shell.repair.z) ?? tfs("ui.ai.coordinates", {
            x: shell.repair.x,
            y: shell.repair.y,
            z: shell.repair.z,
          }), undefined, stationAiStyle.location),
      ] : [text(`ai/shell/${index}/idle`, tfs("ui.ai.shell_no_repair"), undefined, stationAiStyle.shellRepair)]),
    ], { style: stationAiStyle.shellSummary }),
    actionPress(
      shell.repair ? `ai/deploy/${shell.id}` : `ai/patrol/${shell.id}`,
      tfs("ui.ai.deploy", { id: shell.id }),
      context,
      "deploy",
      shell.id,
      stationAiStyle.deploy,
      "primary",
    ),
  ], { style: stationAiStyle.shellRow }));
}

function pilotInstructionNode(repair: StationAiRepair, active: boolean): UiNode {
  const instruction = text("ai/pilot/instruction", renderLabel(repair.instruction), undefined, stationAiStyle.detail);
  if (!active) return instruction;
  if (repair.hand_action === "apply") return column("ai/pilot/apply", [instruction]);
  if (repair.hand_action === "lift_bin") return column("ai/pilot/lift_bin", [instruction]);
  return instruction;
}

function lawCards(): UiNode[] {
  return [
    text("ai/law/crew", tfs("ui.ai.law.crew"), undefined, stationAiStyle.law),
    text("ai/law/orders", tfs("ui.ai.law.orders"), undefined, stationAiStyle.law),
    text("ai/law/systems", tfs("ui.ai.law.systems"), undefined, stationAiStyle.law),
  ];
}

function tabNodes(context: StationAiPanelContext): UiNode[] {
  return TABS.map(({ id, key }) => {
    const selected = context.data?.tab === id;
    return actionPress(
      `ai/tab/${id}`,
      tfs(key),
      context,
      "tab",
      id,
      { ...stationAiStyle.tab, ...(selected ? stationAiStyle.tabSelected : {}) },
      selected ? "selected" : "default",
    );
  });
}

function panelBody(context: StationAiPanelContext, view: GameplayView): UiNode[] {
  const data = context.data;
  if (!data) return [text("ai/unavailable", tfs("ui.ai.unavailable"), undefined, stationAiStyle.empty)];
  const cleared = data.cleared;
  const report = stationAiReport(view, context);
  const clearedLine = report?.line ?? (cleared ? stationAiClearedLine(cleared) : undefined);
  const body: UiNode[] = [
    row("ai/summary", some(
      text("ai/count", tfs("ui.ai.count", { count: data.count }), undefined, stationAiStyle.stat),
      text("ai/faults", tfs("ui.ai.faults", { count: data.faults }), undefined,
        data.faults ? { ...stationAiStyle.stat, ...stationAiStyle.alert } : stationAiStyle.stat),
      data.host ? text("ai/host", tfs("ui.ai.host", { host: data.host }), undefined, stationAiStyle.host) : null,
    ), { style: stationAiStyle.summary }),
    ...(data.note ? [text("ai/note", renderLabel(data.note), undefined, stationAiStyle.note)] : []),
    ...(cleared && clearedLine !== undefined ? [
      text("ai/cleared", clearedLine, undefined, stationAiStyle.cleared),
      ...(report
        ? [press(
          report.id,
          tfs("ui.ai.report"),
          (event, rawView) => reportStationAiClearance(event.id, report, rawView),
          { style: stationAiStyle.report },
        )]
        : []),
    ] : []),
    ...(!data.pilot && data.online && data.shells.length > 0 ? [text("ai/core", tfs("ui.ai.core"), undefined, stationAiStyle.core)] : []),
    ...(data.pilot ? [
      text("ai/pilot", tfs("ui.ai.piloting", { id: data.pilot.id, name: data.pilot.name }), undefined, stationAiStyle.pilot),
      ...(data.pilot.repair ? [
        text("ai/pilot/repair", tfs(data.pilot.repair.distance === 1
          ? "ui.ai.pilot_repair"
          : "ui.ai.pilot_repair_plural", {
          name: data.pilot.repair.name,
          location: locationText(
            data.pilot.repair.area,
            data.pilot.repair.x,
            data.pilot.repair.y,
            data.pilot.repair.z,
          ) ?? tfs("ui.ai.coordinates", {
            x: data.pilot.repair.x,
            y: data.pilot.repair.y,
            z: data.pilot.repair.z,
          }),
          status: renderLabel(data.pilot.repair.status),
          distance: data.pilot.repair.distance,
        }), undefined, stationAiStyle.pilotRepair),
        pilotInstructionNode(data.pilot.repair, context.active),
      ] : []),
    ] : []),
  ];

  if (data.tab === "laws") {
    body.push(column("ai/laws", lawCards(), { style: stationAiStyle.laws }));
  } else if (data.tab === "research") {
    const feed = unlockFeedFromDocument(context.document);
    if (feed) {
      const canUnlock = context.active && offered(context, "ai_unlock");
      body.push(buildWiredUnlockTree({
        treeId: "ai/research/tree",
        feed,
        state: currentAiTreeState(context.document),
        getState: () => currentAiTreeState(context.document),
        canUnlock,
        unlockLabel: tfs("research.ai.unlock"),
        emptyPrompt: tfs("research.ai.empty"),
        detailWidth: 220,
        ...(data.palette ? { palette: data.palette } : {}),
        onStatePatch: (patch) => patchAiTreeState(context.document, patch),
        onUnlock: (nodeId) => scriptAction(context.document, "ai_unlock", nodeId),
      }));
    } else {
      body.push(text("ai/research/empty", tfs("research.ai.empty"), undefined, stationAiStyle.empty));
    }
  } else {
    const focused = focusCard(context);
    if (focused) body.push(focused);
    if (!data.pilot && (data.tab === "cameras" || data.tab === "alerts")) {
      body.push(text("ai/shells/title", tfs("ui.ai.shells"), undefined, stationAiStyle.sectionTitle));
      body.push(...shellRows(context));
    }
    const devices = data.devices;
    const titleKey = data.tab === "alerts"
      ? "ui.ai.tab.alerts"
      : data.tab === "cameras"
        ? "ui.ai.tab.cameras"
        : "ui.ai.devices";
    const emptyKey = data.online && data.tab === "alerts"
      ? "ui.ai.no_alerts"
      : data.online && data.tab === "cameras"
        ? "ui.ai.no_cameras"
        : "ui.ai.empty";
    body.push(text("ai/devices/title", tfs(titleKey), undefined, stationAiStyle.sectionTitle));
    body.push(...(devices.length
      ? devices.map((device, index) => deviceRow(context, device, index))
      : [text("ai/devices/empty", tfs(emptyKey), undefined, stationAiStyle.empty)]));
  }
  return body;
}

export function stationAiRemoteContext(
  view: GameplayView,
  context: StationAiPanelContext,
): StationAiRemoteContext | null {
  const pilot = context?.data?.pilot;
  const remote = view.state.remote;
  if (!context?.active || !pilot || !isValidCameraKey(pilot.camera_key)
    || remote?.active !== true || remote.camera !== pilot.camera_key
    || !isCameraGeneration(remote.generation)) return null;
  return {
    camera: pilot.camera_key,
    generation: remote.generation,
    scope: remoteHudScope(pilot.camera_key, remote.generation),
    remoteView: {
      body: remote.body,
      state: remote.state ?? {},
      documents: remote.documents ?? {},
      log: remote.log ?? [],
    },
  };
}

export function stationAiViewport(
  context: StationAiPanelContext | null,
  remote: StationAiRemoteContext | null,
  renderRemoteHud: RemoteHudRenderer,
): UiNode[] {
  const pilot = context?.data?.pilot;
  if (!pilot) return [];
  const children: UiNode[] = [];
  if (remote) {
    children.push(Viewport({
      id: "ai/viewport",
      camera: remote.camera,
      interactive: true,
      label: pilot.name,
      cls: ["remote-viewport"],
      style: stationAiStyle.remoteLayer,
    }));
    children.push(panel("ai/remote-hud", renderRemoteHud(remote.remoteView, remote.scope), {
      cls: ["hud", "remote-hud-layer"],
      style: stationAiStyle.remoteLayer,
    }));
  } else {
    children.push(panel("ai/remote-pending", [
      text("ai/remote-pending/text", tfs("ui.ai.remote_pending"), ["remote-status-note"]),
    ], {
      cls: ["hud", "remote-status-overlay"],
      style: stationAiStyle.remoteLayer,
    }));
  }
  return [panel("ai/remote-stage", children, { style: { ...stationAiStyle.remoteStage, ...stationAiStyle.remoteLayer } })];
}

export function stationAiPanel(view: GameplayView, context: StationAiPanelContext | null): UiNode | null {
  if (!context) {
    aiTreeState = undefined;
    return null;
  }
  const data = context.data;
  const toolbar = row("ai/header", some(
    column("ai/heading", [
      text("ai/title", tfs("ui.ai.title"), undefined, stationAiStyle.title),
      text("ai/connection", tfs(data?.online ? "ui.ai.online" : "ui.ai.offline"),
        undefined, { ...stationAiStyle.connection, ...(data?.online ? stationAiStyle.online : stationAiStyle.offline) }),
    ], { style: stationAiStyle.heading }),
    text("ai/spacer", "", ["grow"]),
    actionPress("ai/refresh", tfs("ui.ai.refresh"), context, "refresh", "now", stationAiStyle.toolbarButton, "ghost"),
    actionPress("ai/toggle", tfs(data?.minimized ? "ui.ai.restore" : "ui.ai.minimize"), context, "toggle", "flip", stationAiStyle.toolbarButton, "ghost"),
    data?.pilot ? actionPress("ai/recall", tfs("ui.ai.recall"), context, "recall", "stop", stationAiStyle.recall, "primary") : null,
  ), { style: stationAiStyle.toolbar });
  const navigation = column("ai/navigation", some(
    toolbar,
    data && !data.minimized ? row("ai/tabs", tabNodes(context), { style: stationAiStyle.tabs }) : null,
  ), { cls: ["grow"] });
  if (data && !data.minimized && data.tab === "research") {
    return panel("ai/panel", [
      Toolbar("ai/panel/toolbar", [navigation]),
      column("ai/panel/body/research", panelBody(context, view), {
        cls: ["doc-body", "grow"],
        style: { minHeight: 0 },
      }),
    ], {
      cls: ["screen", "pane"],
      style: {
        ...stationAiStyle.panel,
        position: "absolute",
        left: 12,
        top: 12,
        width: 660,
        maxWidth: "72%",
        height: "55%",
        maxHeight: "56%",
      },
    });
  }
  const footer = data && !data.minimized && data.pages > 1
    ? [row("ai/pager", [
        actionPress("ai/prev", tfs("ui.ai.previous"), context, "page", "prev", stationAiStyle.pageButton, "ghost", data.page <= 1),
        text("ai/page", tfs("ui.ai.page", { page: data.page, pages: data.pages }), undefined, stationAiStyle.page),
        actionPress("ai/next", tfs("ui.ai.next"), context, "page", "next", stationAiStyle.pageButton, "ghost", data.page >= data.pages),
      ], { style: stationAiStyle.pager })]
    : undefined;
  return screen("ai/panel", {
    toolbar: [navigation],
    body: data?.minimized ? [] : panelBody(context, view),
    ...(footer ? { footer } : {}),
  }, {
    cls: ["pane"],
    ...(data ? { bodyKey: `${data.tab}/${data.page}/${data.focus?.mac ?? "list"}` } : {}),
    style: {
      ...stationAiStyle.panel,
      position: "absolute",
      left: 12,
      top: 12,
      width: 410,
      maxWidth: "48%",
      height: data?.minimized ? 53 : "55%",
      maxHeight: "56%",
    },
  });
}

export function stationAiWatchFeed(context: StationAiPanelContext | null): UiNode | null {
  const target = context?.data?.watching;
  if (!context?.active || !target) return null;
  return panel("ai/watch-pane", [
    row("ai/watch-toolbar", [
      text("ai/watch-title", tfs("ui.ai.watching", { target }), undefined, stationAiStyle.watchTitle),
      text("ai/watch-spacer", "", ["grow"]),
      actionPress("ai/stop_watch", tfs("ui.ai.stop_watch"), context, "stop_watch", "stop", stationAiStyle.stopWatch, "ghost"),
    ], { style: stationAiStyle.watchToolbar }),
    Viewport({
      id: "ai/watch",
      camera: STATION_AI_WATCH_CAMERA,
      label: target,
      style: stationAiStyle.watchViewport,
    }),
  ], {
    cls: ["pane"],
    style: { ...stationAiStyle.watchPane, position: "absolute", right: 12, top: 164, width: 320, height: 280 },
  });
}
