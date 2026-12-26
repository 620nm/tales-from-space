// One pane per open document. The discriminator picks the body — script,
// or the generic module document — and a module document's `presentation`
// picks the SHAPE it is drawn in, never a renderer and never an act
// (docs/tgui/documents.md).
import type { Json, UiNode } from "@lunatic/ui";
import { Section, camerasFromView } from "@lunatic/ui";
import type { GameplayView } from "./model";
import type {
  BuildState,
  DocumentIdentity,
  DocumentState,
  ModuleState,
  PanelDocument,
  ScriptState,
  ShelfState,
} from "./document-model";
import type {
  AnalyzerState,
  CameraMonitorState,
  CopierState,
  DialsState,
  DockPanelState,
  ElectrolyzerState,
  FaxState,
  OperatingComputerState,
  PaperState,
  PipePanelState,
  PowerState,
  PyrolyzerState,
  ScrubberState,
  StatusDisplayState,
  HelmState,
  IntakeState,
  StripState,
  SurgeryChoicesState,
  TurbineState,
  VesselPanelState,
} from "./document-model";
import { documentAction } from "./document-action";
import { moduleBody } from "./documents-modules";
import { controlWorkspace } from "./documents-controls";
import { shelfBody } from "./documents/shelf";
import { buildBody } from "./documents/build";
import {
  computerPane,
  desktopPane,
  isDesktop,
  lockParts,
  programmingTool,
  programmingWallpaper,
  type RemoteHudRenderer,
} from "./documents-desktop";
import { cockpitPane, isCockpit } from "./documents/cockpit";
import {
  filePanes,
  guard,
  retainOpenFileBuffers,
  retainWorkspaces,
  sweepRemoteFileBuffers,
  sweepRemoteWorkspaces,
} from "./files";
import { retainEmbeddedTabs, sweepRemoteEmbeddedTabs } from "./documents-embedded";
import {
  cameraMonitorParts,
  retainCameraMonitorState,
  sweepRemoteCameraMonitorState,
} from "./documents/camera-monitor";
import { linkMeta, refusalDialog, retainRefusals, sweepRemoteRefusals } from "./documents-device";
import { MAIN_HUD_SCOPE, documentPrefix, type HudScope } from "./hud-scope";
import { bind, column, entry, nodeCount, press, row, screen, some, text, withBindScope } from "./view";
import * as S from "./strings";
import { readoutText } from "./labels";
import { actionSurface } from "./actions";
import { gearSurface } from "./documents/gear-power";
import { isAfterlifeDocument } from "./lobby/afterlife";
import { isCrewDocument } from "./lobby";
import { paperBody } from "./documents-paper";
import { faxBody } from "./documents-fax";
import { copierBody } from "./documents-copier";
import { turbineParts } from "./documents-turbine";
import { scrubberBody } from "./documents-scrubber";
import { dialsBody } from "./documents/dials";
import { statusDisplayBody } from "./documents/status-display";
import { intakeBody } from "./documents/intake";
import { helmBody } from "./documents/helm";
import { powerBody } from "./documents/power";
import { operatingComputerBody } from "./medical/operating-computer";
import { surgeryChoicesBody } from "./medical/surgery";
import { stripBody } from "./documents/strip";
import { pipePanelBody } from "./documents/pipe-panel";
import { vesselBody } from "./documents/vessel";
import { dockBody } from "./documents/dock";
import { pyrolyzerBody } from "./documents/pyrolyzer";
import { analyzerBody } from "./documents/analyzer";
import { electrolyzerBody } from "./documents/electrolyzer";
import { airAlarmBody, airAlarmView } from "./documents/air-alarm";
import { isStationAiDocument } from "./documents/station-ai";

const WIDTH: Record<string, number> = {
  modules: 420,
  build: 420,
  choices: 460,
  visual_choices: 520,
  shelf: 460,
  panes: 640,
  paper: 620,
  fax: 760,
  copier: 620,
  turbine: 460,
  camera_monitor: 980,
  scrubber: 460,
  dials: 520,
  status_display: 420,
  helm: 480,
  intake: 560,
  power: 460,
  operating_computer: 460,
  surgery_choices: 460,
  strip: 460,
  pipe: 460,
  vessel: 440,
  dock: 460,
  pyrolyzer: 460,
  analyzer: 440,
  electrolyzer: 460,
  air_alarm: 460,
};

type WritingScriptState = PaperState | FaxState | CopierState;
function writingScript(data: Json | undefined): WritingScriptState | undefined {
  if (!data || typeof data !== "object" || Array.isArray(data)) return undefined;
  const kind = (data as { kind?: unknown }).kind;
  if (kind !== "paper" && kind !== "fax" && kind !== "copier") return undefined;
  return { ...(data as Record<string, Json>), document: kind } as unknown as WritingScriptState;
}
function shelfScript(data: Json | undefined): ShelfState | undefined {
  if (!data || typeof data !== "object" || Array.isArray(data)) return undefined;
  return (data as { kind?: unknown }).kind === "shelf" ? data as unknown as ShelfState : undefined;
}
function buildScript(data: Json | undefined): BuildState | undefined {
  if (!data || typeof data !== "object" || Array.isArray(data)) return undefined;
  return (data as { kind?: unknown }).kind === "build" ? data as unknown as BuildState : undefined;
}
function scrubberScript(data: Json | undefined): ScrubberState | undefined {
  if (!data || typeof data !== "object" || Array.isArray(data)) return undefined;
  return (data as { kind?: unknown }).kind === "scrubber" ? data as unknown as ScrubberState : undefined;
}
function powerScript(data: Json | undefined): PowerState | undefined {
  if (!data || typeof data !== "object" || Array.isArray(data)) return undefined;
  return (data as { kind?: unknown }).kind === "power" ? data as unknown as PowerState : undefined;
}
function turbineScript(data: Json | undefined): TurbineState | undefined {
  if (!data || typeof data !== "object" || Array.isArray(data)) return undefined;
  return (data as { kind?: unknown }).kind === "turbine" ? data as unknown as TurbineState : undefined;
}
function cameraMonitorScript(data: Json | undefined): CameraMonitorState | undefined {
  if (!data || typeof data !== "object" || Array.isArray(data)) return undefined;
  return (data as { kind?: unknown }).kind === "camera_monitor"
    ? data as unknown as CameraMonitorState
    : undefined;
}
function dialsScript(data: Json | undefined): DialsState | undefined {
  if (!data || typeof data !== "object" || Array.isArray(data)) return undefined;
  return (data as { kind?: unknown }).kind === "dials" ? data as unknown as DialsState : undefined;
}
function statusDisplayScript(data: Json | undefined): StatusDisplayState | undefined {
  if (!data || typeof data !== "object" || Array.isArray(data)) return undefined;
  return (data as { kind?: unknown }).kind === "status_display" ? data as unknown as StatusDisplayState : undefined;
}
function intakeScript(data: Json | undefined): IntakeState | undefined {
  if (!data || typeof data !== "object" || Array.isArray(data)) return undefined;
  return (data as { kind?: unknown }).kind === "intake" ? data as unknown as IntakeState : undefined;
}
function helmScript(data: Json | undefined): HelmState | undefined {
  if (!data || typeof data !== "object" || Array.isArray(data)) return undefined;
  return (data as { kind?: unknown }).kind === "helm" ? data as unknown as HelmState : undefined;
}
function operatingComputerScript(data: Json | undefined): OperatingComputerState | undefined {
  if (!data || typeof data !== "object" || Array.isArray(data)) return undefined;
  return (data as { kind?: unknown }).kind === "operating_computer"
    ? data as unknown as OperatingComputerState
    : undefined;
}
function surgeryChoicesScript(data: Json | undefined): SurgeryChoicesState | undefined {
  if (!data || typeof data !== "object" || Array.isArray(data)) return undefined;
  return (data as { kind?: unknown }).kind === "surgery_choices"
    ? data as unknown as SurgeryChoicesState
    : undefined;
}
function stripScript(data: Json | undefined): StripState | undefined {
  if (!data || typeof data !== "object" || Array.isArray(data)) return undefined;
  return (data as { kind?: unknown }).kind === "strip" ? data as unknown as StripState : undefined;
}
function pipePanelScript(data: Json | undefined): PipePanelState | undefined {
  if (!data || typeof data !== "object" || Array.isArray(data)) return undefined;
  const rec = data as { kind?: unknown; machine?: unknown };
  return rec.kind === "pipe" && typeof rec.machine === "string" ? data as unknown as PipePanelState : undefined;
}
function vesselScript(data: Json | undefined): VesselPanelState | undefined {
  if (!data || typeof data !== "object" || Array.isArray(data)) return undefined;
  const kind = (data as { kind?: unknown }).kind;
  return kind === "canister" || kind === "tank" || kind === "held_tank" || kind === "meter"
    ? data as unknown as VesselPanelState
    : undefined;
}
function dockScript(data: Json | undefined): DockPanelState | undefined {
  if (!data || typeof data !== "object" || Array.isArray(data)) return undefined;
  return (data as { kind?: unknown }).kind === "dock" ? data as unknown as DockPanelState : undefined;
}
function pyrolyzerScript(data: Json | undefined): PyrolyzerState | undefined {
  if (!data || typeof data !== "object" || Array.isArray(data)) return undefined;
  return (data as { kind?: unknown }).kind === "pyrolyzer" ? data as unknown as PyrolyzerState : undefined;
}
function analyzerScript(data: Json | undefined): AnalyzerState | undefined {
  if (!data || typeof data !== "object" || Array.isArray(data)) return undefined;
  return (data as { kind?: unknown }).kind === "analyzer" ? data as unknown as AnalyzerState : undefined;
}
function electrolyzerScript(data: Json | undefined): ElectrolyzerState | undefined {
  if (!data || typeof data !== "object" || Array.isArray(data)) return undefined;
  return (data as { kind?: unknown }).kind === "electrolyzer" ? data as unknown as ElectrolyzerState : undefined;
}

const REMOTE_WINDOW_KEY_MAX = 64;

function sanitizeWindowKeyPart(value: unknown): string {
  if (typeof value !== "string") return "";
  const trimmed = value.trim();
  if (!trimmed) return "";
  const cleaned = trimmed
    .replace(/[^A-Za-z0-9._/-]+/g, "_")
    .replace(/\.{2,}/g, "_")
    .replace(/\/+/g, "/")
    .replace(/^\/+|\/+$/g, "");
  return /[A-Za-z0-9]/.test(cleaned) ? cleaned : "";
}

function asRecord(value: unknown): Record<string, unknown> | undefined {
  return value && typeof value === "object" && !Array.isArray(value)
    ? (value as Record<string, unknown>)
    : undefined;
}

function scriptDataKeyParts(data: unknown): string[] {
  const rec = asRecord(data);
  if (!rec) return [];
  const kind = sanitizeWindowKeyPart(rec.kind);
  if (kind) {
    if (kind === "pipe") {
      const machine = sanitizeWindowKeyPart(rec.machine);
      return machine ? [kind, machine] : [kind];
    }
    if (kind === "dock") {
      const mode = sanitizeWindowKeyPart(rec.mode);
      return mode ? [kind, mode] : [kind];
    }
    return [kind];
  }
  const view = sanitizeWindowKeyPart(rec.view);
  if (view) return [view];
  const app = sanitizeWindowKeyPart(rec.app);
  if (app) return [app];
  return [];
}

function formatRemoteWindowKey(parts: string[]): string {
  const cleaned = parts.map(sanitizeWindowKeyPart).filter(Boolean);
  const body = cleaned.length ? cleaned.join("/") : "fallback";
  const full = `remote/${body}`
    .replace(/\/+/g, "/")
    .replace(/\.{2,}/g, "_")
    .slice(0, REMOTE_WINDOW_KEY_MAX)
    .replace(/\/+$/, "");
  return full.length > "remote".length ? full : "remote/fallback";
}

/** Deterministic semantic window key for a remote modal, independent of transient doc slots. */
export function remoteWindowKey(doc: PanelDocument): string {
  const state = asRecord(doc.state);
  if (!state) return "remote/fallback";
  const docType = sanitizeWindowKeyPart(state.document);
  const channel = sanitizeWindowKeyPart(state.channel);
  if (docType === "script") {
    const dataParts = scriptDataKeyParts(state.data);
    const channelPart = channel && channel !== dataParts[0] ? [channel] : [];
    return formatRemoteWindowKey(["script", ...channelPart, ...dataParts]);
  }
  const script = asRecord(state.script);
  const scriptChannel = sanitizeWindowKeyPart(script?.channel);
  const scriptParts = scriptDataKeyParts(script?.data);
  const presentation = sanitizeWindowKeyPart(state.presentation);
  const hasModuleShape = docType === "modules"
    || state.include_native === true
    || presentation.length > 0
    || state.stores !== undefined
    || state.contact_locked === true
    || script !== undefined
    || state.readouts !== undefined
    || state.toggles !== undefined;
  if (hasModuleShape) {
    const channelPart = scriptChannel && scriptChannel !== scriptParts[0]
      ? [scriptChannel]
      : channel && channel !== scriptParts[0]
        ? [channel]
        : [];
    const subParts: string[] = [...channelPart, ...scriptParts];
    if (!subParts.length) {
      if (state.stores !== undefined) subParts.push("files");
      else if (state.contact_locked === true) subParts.push("locked");
      else if (script?.linked !== undefined) subParts.push("controls");
      else subParts.push(presentation || "modules");
    } else if (script?.linked !== undefined && state.stores === undefined && state.contact_locked !== true) {
      subParts.push("controls");
    }
    return formatRemoteWindowKey(["modules", ...subParts]);
  }
  if (docType) return formatRemoteWindowKey([docType, ...(channel ? [channel] : [])]);
  if (channel) return formatRemoteWindowKey([channel]);
  return "remote/fallback";
}

/** Drop remote document local-state entries outside `activePrefix` (or all when null). */
export function sweepRemoteDocumentState(activePrefix: string | null): void {
  sweepRemoteFileBuffers(activePrefix);
  sweepRemoteWorkspaces(activePrefix);
  sweepRemoteEmbeddedTabs(activePrefix);
  sweepRemoteCameraMonitorState(activePrefix);
  sweepRemoteRefusals(activePrefix);
}

export function documents(
  view: GameplayView,
  renderRemoteHud?: RemoteHudRenderer,
  scope: HudScope = MAIN_HUD_SCOPE,
  panelDocuments?: readonly PanelDocument[],
): UiNode[] {
  return withBindScope(scope, () => {
    const prefix = documentPrefix(scope);
    const nestedRemoteHud = scope.inViewport ? undefined : renderRemoteHud;
    const open = (panelDocuments ?? Object.values(view.documents ?? {})).filter((doc) => !actionSurface(doc) && !gearSurface(doc) && !isCrewDocument(doc)
      && !isAfterlifeDocument(doc) && !isStationAiDocument(doc));
    if (scope.inViewport) sweepRemoteDocumentState(prefix);
    retainOpenFileBuffers(open, prefix);
    retainWorkspaces(open, prefix);
    retainEmbeddedTabs(open, prefix);
    retainCameraMonitorState(open, prefix);
    retainRefusals(open, prefix);
    return open.map((doc) => {
      const id = `${prefix}/${doc.id}/${doc.generation}`;
    // A provider that sent no state, or one that is not a record, still
    // gets its frame and its close press rather than taking the
    // interface down.
    const state: Partial<DocumentState> = doc.state ?? {};
    const active = state.status === undefined || state.status >= 2;
    // The close lives in the host's title bar, named by the window
    // descriptor below. No node draws it, so only the meaning is
    // registered: the host's press arrives under this id.
    bind(`${id}/close`, guard(id, {
      kind: "close",
      document: doc.id,
      generation: doc.generation,
    }));
    let body: UiNode[];
    let extraToolbar: UiNode[] = [];
    let width = WIDTH.modules;
    if (state.document === "script") {
      const shelf = shelfScript(state.data);
      const build = buildScript(state.data);
      const writing = writingScript(state.data);
      const turbine = turbineScript(state.data);
      const cameraMonitor = cameraMonitorScript(state.data);
      const scrubber = scrubberScript(state.data);
      const dials = dialsScript(state.data);
      const statusDisplay = statusDisplayScript(state.data);
      const helm = helmScript(state.data);
      const intake = intakeScript(state.data);
      const power = powerScript(state.data);
      const operatingComputer = operatingComputerScript(state.data);
      const surgeryChoices = surgeryChoicesScript(state.data);
      const strip = stripScript(state.data);
      const pipe = pipePanelScript(state.data);
      const vessel = vesselScript(state.data);
      const dock = dockScript(state.data);
      const pyrolyzer = pyrolyzerScript(state.data);
      const analyzer = analyzerScript(state.data);
      const electrolyzer = electrolyzerScript(state.data);
      const airAlarm = airAlarmView(state.data);
      if (shelf) {
        width = WIDTH.shelf;
        body = shelfBody(id, doc, shelf, active);
      } else if (build) {
        width = WIDTH.build;
        body = buildBody(id, doc, build, active);
      } else if (scrubber) {
        width = WIDTH.scrubber;
        body = scrubberBody(id, doc, scrubber, (state as Partial<ScriptState>).live, active);
      } else if (pipe) {
        width = WIDTH.pipe;
        body = pipePanelBody(id, doc, pipe, (state as Partial<ScriptState>).live, active);
      } else if (power) {
        width = WIDTH.power;
        body = powerBody(id, doc, power, (state as Partial<ScriptState>).live, active);
      } else if (vessel) {
        width = WIDTH.vessel;
        body = vesselBody(id, doc, vessel, (state as Partial<ScriptState>).live, active);
      } else if (dock) {
        width = WIDTH.dock;
        body = dockBody(id, doc, dock, (state as Partial<ScriptState>).live, active);
      } else if (pyrolyzer) {
        width = WIDTH.pyrolyzer;
        body = pyrolyzerBody(id, doc, pyrolyzer, (state as Partial<ScriptState>).live, active);
      } else if (analyzer) {
        width = WIDTH.analyzer;
        body = analyzerBody(id, doc, analyzer, (state as Partial<ScriptState>).live);
      } else if (electrolyzer) {
        width = WIDTH.electrolyzer;
        body = electrolyzerBody(id, doc, electrolyzer, (state as Partial<ScriptState>).live, active);
      } else if (airAlarm) {
        width = WIDTH.air_alarm;
        body = airAlarmBody(id, doc, airAlarm, active);
      } else if (dials) {
        width = WIDTH.dials;
        body = dialsBody(id, doc, dials, (state as Partial<ScriptState>).live, active);
      } else if (statusDisplay) {
        width = WIDTH.status_display;
        body = statusDisplayBody(id, doc, statusDisplay, active);
      } else if (intake) {
        width = WIDTH.intake;
        // The script requests a feed. Only this viewer's roster confirms admission.
        const live = intake.camera && camerasFromView(view).some((camera) => camera.key === intake.camera);
        body = intakeBody(id, doc, live ? intake : { ...intake, camera: undefined }, active);
      } else if (helm) {
        width = WIDTH.helm;
        body = helmBody(id, doc, helm, active);
      } else if (operatingComputer) {
        width = WIDTH.operating_computer;
        body = operatingComputerBody(id, doc, operatingComputer, (state as Partial<ScriptState>).live, active);
      } else if (surgeryChoices) {
        width = WIDTH.surgery_choices;
        body = surgeryChoicesBody(id, doc, surgeryChoices, active);
      } else if (strip) {
        width = WIDTH.strip;
        body = stripBody(id, doc, strip, active);
      } else if (cameraMonitor) {
        const parts = cameraMonitorParts(id, doc, cameraMonitor, view, active);
        const refusal = refusalDialog(id, doc, state as Partial<ModuleState>);
        return screen(id, {
          toolbar: parts.toolbar,
          body: parts.body,
          ...(active ? {} : { footer: [text(`${id}/status`, S.tfs("ui.document.unavailable"), ["doc-unavailable"])] }),
          ...(refusal ? { overlay: [refusal] } : {}),
        }, {
          cls: ["pane", "doc-pane", "cam-monitor-pane"],
          style: { width: "100%", height: "100%" },
        });
      } else if (turbine) {
        width = WIDTH.turbine;
        const parts = turbineParts(id, doc, turbine, active);
        extraToolbar = parts.toolbar;
        body = parts.body;
      } else if (writing?.document === "paper") {
        width = WIDTH.paper;
        body = paperBody(id, doc, writing, active, scope.scopeKey);
      } else if (writing?.document === "fax") {
        width = WIDTH.fax;
        body = faxBody(id, doc, writing, active);
      } else if (writing?.document === "copier") {
        width = WIDTH.copier;
        body = copierBody(id, doc, writing, active);
      } else if (isDesktop(state.data)) return desktopPane(id, doc, state, active, undefined, view, nestedRemoteHud);
      else if (isCockpit(state.data)) return cockpitPane(id, doc, state, active, view, nestedRemoteHud);
      else body = scriptRows(id, doc, state, active);
    } else {
      // Anything a provider does not name is read as a module document,
      // which is what every field below is optional for.
      const module = state as Partial<ModuleState>;
      if (module.script && isDesktop(module.script.data))
        return desktopPane(id, doc, module.script, active, module, view, nestedRemoteHud);
      else {
        // A contact's window is titled with the tool it is worked through
        // (below); its workspace bar names the target it reaches.
        const tool = programmingTool(module.script?.data);
        if (module.contact_locked) return computerPane(id, lockParts(id, doc, module, active), programmingWallpaper(module.script?.data));
        if (module.stores) return computerPane(id, filePanes(id, doc, module, active, [], tool), programmingWallpaper(module.script?.data));
        const power = powerScript(module.script?.data);
        const airAlarm = airAlarmView(module.script?.data);
        const hasControls = module.script?.linked !== undefined;
        width = hasControls
          ? 920
          : power
            ? WIDTH.power
            : WIDTH[module.presentation ?? "modules"] ?? WIDTH.modules;
        const own = airAlarm ? airAlarmBody(id, doc, airAlarm, active) : [];
        body = [
          ...(power ? powerBody(id, doc, power, module.script?.live, active) : []),
          ...own,
          // The alarm's page has drawn its readings and presses already.
          ...moduleBody(id, doc, airAlarm && module.script
            ? { ...module, script: { ...module.script, data: {} } } : module, active),
          // An alarm alone says so itself; this window has no Details to send to.
          ...(hasControls && !(airAlarm && !module.script?.linked?.length)
            ? controlWorkspace(id, doc, module, active, nodeCount(own)) : []),
        ];
      }
    }
    // The host window's body is bare: the padding a document reads at
    // belongs to the document, not to every surface the pack opens.
    const module = state as Partial<ModuleState>;
    const link = linkMeta(id, module, ["doc-heading-meta"], ["doc-heading-state"]);
    const refusal = refusalDialog(id, doc, module);
    const toolbar = [
      ...(link ? [row(`${id}/head`, [link], { cls: ["doc-head"] })] : []),
      ...extraToolbar,
    ];
    const wrappedBody = body.length === 1 && body[0]?.class?.includes("doc-body")
      ? body
      : [column(`${id}/document`, body.length ? body : [text(`${id}/empty`, S.tfs("ui.document.empty"), ["hint"])], { cls: ["doc-body"] })];
    return screen(id, {
      ...(toolbar.length ? { toolbar } : {}),
      body: wrappedBody,
      ...(active ? {} : { footer: [text(`${id}/status`, S.tfs("ui.document.unavailable"), ["doc-unavailable"])] }),
      ...(refusal ? { overlay: [refusal] } : {}),
    }, {
      fit: true,
      cls: ["pane", "doc-pane"],
      style: { width, maxWidth: "100%" },
    });
  }).map((node, index) => {
    const doc = open[index]!;
    const module = doc.state as Partial<ModuleState>;
    // A contact's window wears the tool in hand; its workspace bar names
    // the device (ui/files.ts `workspaceHeading`).
    const tool = programmingTool(module?.script?.data);
    const titleAsset = tool?.sprite ?? doc.owner_sprite ?? module?.owner_sprite;
    const id = `${prefix}/${doc.id}/${doc.generation}`;
    const save = `${id}/editor/save`;
    const script = (doc.state ?? {}) as Partial<ScriptState>;
    const plainScript = script.document === "script"
      && !shelfScript(script.data) && !buildScript(script.data)
      && !writingScript(script.data) && !turbineScript(script.data) && !cameraMonitorScript(script.data) && !scrubberScript(script.data)
      && !dialsScript(script.data) && !statusDisplayScript(script.data) && !helmScript(script.data) && !intakeScript(script.data)
      && !powerScript(script.data) && !pipePanelScript(script.data)
      && !vesselScript(script.data) && !dockScript(script.data) && !pyrolyzerScript(script.data) && !analyzerScript(script.data)
      && !operatingComputerScript(script.data) && !surgeryChoicesScript(script.data)
      && !stripScript(script.data) && !airAlarmView(script.data) && !isDesktop(script.data);
    const computerScreen = node.class?.includes("computer-screen") === true;
    const cameraMonitor = script.document === "script" ? cameraMonitorScript(script.data) : undefined;
    const cameraWindow = cameraMonitor
      ? (() => {
          const isEmbedded = cameraMonitor.source_mode !== "remote_app" && (cameraMonitor.max_panes ?? 1) > 1;
          const allowFullscreen = isEmbedded && cameraMonitor.allow_fullscreen === true;
          return {
            minWidth: isEmbedded ? 560 : 380,
            maximizable: allowFullscreen,
            width: isEmbedded ? 980 : 520,
            height: isEmbedded ? 680 : 500,
          };
        })()
      : null;
    return { ...node, ...(module?.editor?.bound === true && mountedSave(node, save)
      ? { primarySave: save }
      : {}), window: {
      ...(cameraWindow
        ? { minWidth: cameraWindow.minWidth, maximizable: cameraWindow.maximizable }
        : computerScreen
          ? { contentAspectRatio: 16 / 9, minWidth: 740, maximizable: true }
          : { fitContent: true }),
      ...(titleAsset ? { titleAsset } : {}),
      key: scope.inViewport ? remoteWindowKey(doc) : `document/${doc.id}/${doc.generation}`,
      title: tool?.name || doc.title || module?.name || scriptTitle(doc.state ?? {}),
      close: `${id}/close`,
      ...(scope.inViewport ? {} : { document: doc.id, generation: doc.generation }),
      height: cameraWindow ? cameraWindow.height : plainScript ? scriptHeight(script) : helmScript(script.data) ? 592 : 520,
      width: cameraWindow ? cameraWindow.width : Number(node.style?.width) || 520 } };
  });
  });
}

/** Save shortcuts address only a live source editor's enabled save press. */
function mountedSave(node: UiNode, id: string): boolean {
  return (node.id === id && !!node.submit && !node.disabled)
    || (node.children?.some((child) => mountedSave(child, id)) ?? false);
}

/** Rows a plain script body will draw, counted as `dataRows` walks. */
function scriptRowCount(value: Json | undefined, depth = 0): number {
  if (depth > 4 || value == null) return 0;
  if (typeof value !== "object") return 1;
  let rows = 0;
  for (const held of Object.values(value).slice(0, 32)) {
    const sentence = held && typeof held === "object" ? readoutText(held) : "";
    rows += sentence ? 1 : held && typeof held === "object" ? 1 + scriptRowCount(held, depth + 1) : 1;
  }
  return rows;
}

/** A plain script window opens as tall as its rows: a one-press
 *  panel must not cover the world at the full document height. */
function scriptHeight(state: Partial<ScriptState>): number {
  const { readings } = splitLabels(state.data);
  const rows = scriptRowCount(readings) + (state.actions?.length ?? 0);
  return Math.min(520, Math.max(190, 150 + rows * 34));
}

/** A script data record's top-level `labels`: typed labels by action id.
 *  Its `title` names the window instead of reading as a data row. */
function splitLabels(data: Json | undefined): { readings: Json | undefined; labels: Record<string, string> } {
  if (!data || typeof data !== "object" || Array.isArray(data)) return { readings: data, labels: {} };
  const { labels, title: _title, ...readings } = data as Record<string, Json>;
  const named: Record<string, string> = {};
  if (labels && typeof labels === "object" && !Array.isArray(labels))
    for (const [action, label] of Object.entries(labels)) named[action] = readoutText(label);
  return { readings, labels: named };
}

/** Fallback title a script view declares inside its data when the
 *  engine `doc.title` is empty (for example in legacy test fixtures). */
function scriptTitle(state: Partial<DocumentState>): string {
  const data = state.document === "script"
    ? (state as Partial<ScriptState>).data
    : (state as Partial<ModuleState>).script?.data;
  if (!data || typeof data !== "object" || Array.isArray(data)) return "";
  return readoutText((data as Record<string, Json>).title);
}

/** A script view model: its data as readings, its offers as presses. */
function scriptRows(
  id: string,
  doc: DocumentIdentity,
  state: Partial<ScriptState>,
  active: boolean,
): UiNode[] {
  const { readings, labels } = splitLabels(state.data);
  return [
    ...(readings == null ? [] : dataRows(`${id}/data`, readings)),
    ...(state.actions ?? []).map((action, index) => {
    const key = `${id}/action/${index}`;
      if (!action.input)
        // An action declared with no input takes an empty payload.
        return press(key, labels[action.id] || action.id, documentAction(doc, action.id, {}), {
          disabled: !active,
        });
      const box = `${key}/value`;
      const caption = labels[action.id] || action.id;
      return row(
        key,
        [
          text(`${key}/label`, caption, ["grow", "list-label"]),
          entry(box, "", () => undefined, { submitOnly: true, disabled: !active, label: caption }),
          press(
            `${key}/send`,
            S.SET,
            (e) => documentAction(doc, action.id, { value: e.value ?? "" }, "value"),
            { submit: box, variant: "primary", disabled: !active },
          ),
        ],
        { cls: ["list-row"] },
      );
    }),
  ];
}

function dataRows(id: string, value: Json, depth = 0): UiNode[] {
  if (depth > 4 || value == null) return [];
  if (typeof value !== "object") return [text(id, value, ["list-value"])];
  return Object.entries(value)
    .slice(0, 32)
    .flatMap(([key, held], index) => {
      const child = `${id}/${index}`;
      // A typed label is a sentence, drawn as its text without its key.
      const sentence = held && typeof held === "object" ? readoutText(held) : "";
      if (sentence) return [text(child, sentence, ["list-value"])];
      if (held && typeof held === "object")
        return [
          Section(child, key, dataRows(`${child}/value`, held, depth + 1)),
        ];
      return [
        row(
          child,
          some(
            text(`${child}/label`, key, ["grow", "list-label"]),
            text(`${child}/value`, held, ["list-value"]),
          ),
          { cls: ["list-row"] },
        ),
      ];
    });
}
