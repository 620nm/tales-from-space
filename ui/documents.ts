// One pane per open document. The discriminator picks the body — script,
// or the generic module document — and a module document's `presentation`
// picks the SHAPE it is drawn in, never a renderer and never an act
// (docs/tgui/documents.md).
import type { Json, UiNode } from "@lunatic/ui";
import { Section, Toolbar, camerasFromView } from "@lunatic/ui";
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
  AirAlarmState,
  AnalyzerState,
  CameraMonitorState,
  CopierState,
  DialsState,
  DockPanelState,
  ElectrolyzerState,
  FaxState,
  MatterVaultView,
  OperatingComputerState,
  PaperState,
  PipePanelState,
  PowerState,
  ProtolatheState,
  PyrolyzerState,
  ResearchConsoleState,
  ScrubberState,
  ServerRackState,
  ShowerPanelState,
  StatusDisplayState,
  HelmState,
  IntakeState,
  StripState,
  SurgeryChoicesState,
  TilingState,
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
import { cockpitPane } from "./documents/cockpit";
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
import { bind, column, entry, nodeCount, panel as panelBox, press, row, screen, some, text, withBindScope } from "./view";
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
import { tilingBody } from "./documents/tiling";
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
import { showerBody } from "./documents/shower";
import { pyrolyzerBody } from "./documents/pyrolyzer";
import { analyzerBody } from "./documents/analyzer";
import { electrolyzerBody } from "./documents/electrolyzer";
import { retainServerRackState, serverRackBody, sweepRemoteServerRackState } from "./documents/server-rack";
import {
  researchConsoleParts,
  researchQueueSection,
  retainResearchConsoleState,
  sweepRemoteResearchConsoleState,
} from "./documents/research-console";
import {
  protolatheParts,
  retainProtolatheState,
  sweepRemoteProtolatheState,
} from "./documents/protolathe";
import { matterVaultParts } from "./documents/matter-vault";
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
  tiling: 460,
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
  shower: 440,
  pyrolyzer: 460,
  analyzer: 440,
  electrolyzer: 460,
  server_rack: 500,
  research_console: 960,
  protolathe: 580,
  matter_vault: 480,
  air_alarm: 460,
};

type WritingScriptState = PaperState | FaxState | CopierState;
type ScriptPanel =
  | { kind: "shelf"; value: ShelfState }
  | { kind: "build"; value: BuildState }
  | { kind: "scrubber"; value: ScrubberState }
  | { kind: "pipe"; value: PipePanelState }
  | { kind: "power"; value: PowerState }
  | { kind: "vessel"; value: VesselPanelState }
  | { kind: "dock"; value: DockPanelState }
  | { kind: "shower"; value: ShowerPanelState }
  | { kind: "pyrolyzer"; value: PyrolyzerState }
  | { kind: "analyzer"; value: AnalyzerState }
  | { kind: "electrolyzer"; value: ElectrolyzerState }
  | { kind: "server_rack"; value: ServerRackState }
  | { kind: "research_console"; value: ResearchConsoleState }
  | { kind: "protolathe"; value: ProtolatheState }
  | { kind: "matter_vault"; value: MatterVaultView }
  | { kind: "air_alarm"; value: AirAlarmState }
  | { kind: "dials"; value: DialsState }
  | { kind: "tiling"; value: TilingState }
  | { kind: "status_display"; value: StatusDisplayState }
  | { kind: "intake"; value: IntakeState }
  | { kind: "helm"; value: HelmState }
  | { kind: "operating_computer"; value: OperatingComputerState }
  | { kind: "surgery_choices"; value: SurgeryChoicesState }
  | { kind: "strip"; value: StripState }
  | { kind: "camera_monitor"; value: CameraMonitorState }
  | { kind: "turbine"; value: TurbineState }
  | { kind: "writing"; value: WritingScriptState }
  | { kind: "desktop" | "cockpit" | "plain" };

/** Select a script renderer from one discriminator read. */
function scriptPanel(data: Json | undefined): ScriptPanel {
  const record = asRecord(data);
  const kind = record?.kind;
  switch (kind) {
    case "shelf": return { kind, value: data as unknown as ShelfState };
    case "build": return { kind, value: data as unknown as BuildState };
    case "scrubber": return { kind, value: data as unknown as ScrubberState };
    case "pipe":
      if (typeof record?.machine === "string")
        return { kind, value: data as unknown as PipePanelState };
      break;
    case "power": return { kind, value: data as unknown as PowerState };
    case "canister":
    case "tank":
    case "held_tank":
    case "meter":
      return { kind: "vessel", value: data as unknown as VesselPanelState };
    case "dock": return { kind, value: data as unknown as DockPanelState };
    case "shower": return { kind, value: data as unknown as ShowerPanelState };
    case "pyrolyzer": return { kind, value: data as unknown as PyrolyzerState };
    case "analyzer": return { kind, value: data as unknown as AnalyzerState };
    case "electrolyzer": return { kind, value: data as unknown as ElectrolyzerState };
    case "server_rack": return { kind, value: data as unknown as ServerRackState };
    case "research_console": return { kind, value: data as unknown as ResearchConsoleState };
    case "protolathe": return { kind, value: data as unknown as ProtolatheState };
    case "matter_vault": return { kind, value: data as unknown as MatterVaultView };
    case "air_alarm": return { kind, value: record as unknown as AirAlarmState };
    case "dials": return { kind, value: data as unknown as DialsState };
    case "tiling": return { kind, value: data as unknown as TilingState };
    case "status_display": return { kind, value: data as unknown as StatusDisplayState };
    case "intake": return { kind, value: data as unknown as IntakeState };
    case "helm": return { kind, value: data as unknown as HelmState };
    case "operating_computer":
      return { kind, value: data as unknown as OperatingComputerState };
    case "surgery_choices":
      return { kind, value: data as unknown as SurgeryChoicesState };
    case "strip": return { kind, value: data as unknown as StripState };
    case "camera_monitor": return { kind, value: data as unknown as CameraMonitorState };
    case "turbine": return { kind, value: data as unknown as TurbineState };
    case "paper":
    case "fax":
    case "copier":
      return {
        kind: "writing",
        value: { ...(record as Record<string, Json>), document: kind } as unknown as WritingScriptState,
      };
  }
  const alarm = record?.alarm;
  if (alarm && typeof alarm === "object" && !Array.isArray(alarm))
    return { kind: "air_alarm", value: alarm as AirAlarmState };
  if (kind === "desktop") return { kind };
  if (kind === "cockpit") return { kind };
  return { kind: "plain" };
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
  sweepRemoteServerRackState(activePrefix);
  sweepRemoteResearchConsoleState(activePrefix);
  sweepRemoteProtolatheState(activePrefix);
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
    retainServerRackState(open, prefix);
    retainResearchConsoleState(open, prefix);
    retainProtolatheState(open, prefix);
    const panels: (ScriptPanel | undefined)[] = [];
    return open.map((doc) => {
      const id = `${prefix}/${doc.id}/${doc.generation}`;
    // A provider that sent no state, or one that is not a record, still
    // gets its frame and its close press rather than taking the
    // interface down.
    const state: Partial<DocumentState> = doc.state ?? {};
    const panel = state.document === "script"
      ? scriptPanel((state as Partial<ScriptState>).data)
      : undefined;
    panels.push(panel);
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
      const selected = panel!;
      if (selected.kind === "shelf") {
        width = WIDTH.shelf;
        body = shelfBody(id, doc, selected.value, active);
      } else if (selected.kind === "build") {
        width = WIDTH.build;
        body = buildBody(id, doc, selected.value, active);
      } else if (selected.kind === "scrubber") {
        width = WIDTH.scrubber;
        body = scrubberBody(id, doc, selected.value, (state as Partial<ScriptState>).live, active);
      } else if (selected.kind === "pipe") {
        width = WIDTH.pipe;
        body = pipePanelBody(id, doc, selected.value, (state as Partial<ScriptState>).live, active);
      } else if (selected.kind === "power") {
        width = WIDTH.power;
        body = powerBody(id, doc, selected.value, (state as Partial<ScriptState>).live, active);
      } else if (selected.kind === "vessel") {
        width = WIDTH.vessel;
        body = vesselBody(id, doc, selected.value, (state as Partial<ScriptState>).live, active);
      } else if (selected.kind === "dock") {
        width = WIDTH.dock;
        body = dockBody(id, doc, selected.value, (state as Partial<ScriptState>).live, active);
      } else if (selected.kind === "shower") {
        width = WIDTH.shower;
        body = showerBody(id, doc, selected.value, (state as Partial<ScriptState>).live, active);
      } else if (selected.kind === "pyrolyzer") {
        width = WIDTH.pyrolyzer;
        body = pyrolyzerBody(id, doc, selected.value, (state as Partial<ScriptState>).live, active);
      } else if (selected.kind === "analyzer") {
        width = WIDTH.analyzer;
        body = analyzerBody(id, doc, selected.value, (state as Partial<ScriptState>).live);
      } else if (selected.kind === "electrolyzer") {
        width = WIDTH.electrolyzer;
        body = electrolyzerBody(id, doc, selected.value, (state as Partial<ScriptState>).live, active);
      } else if (selected.kind === "server_rack") {
        width = WIDTH.server_rack;
        body = serverRackBody(id, doc, selected.value, (state as Partial<ScriptState>).live, active);
      } else if (selected.kind === "research_console") {
        const queueNode = selected.value.view_mode === "ai_inspector"
          ? null
          : researchQueueSection(id, doc, selected.value, active);
        const parts = researchConsoleParts(id, doc, selected.value, active, {
          ...(queueNode ? { bodyExtra: [queueNode] } : {}),
        });
        return panelBox(id, [
          Toolbar(`${id}/toolbar`, parts.toolbar),
          column(`${id}/body`, parts.body, {
            cls: ["doc-body", "grow"],
            style: { minHeight: 0 },
          }),
          ...(active ? [] : [
            row(`${id}/footer`, [
              text(`${id}/status`, S.tfs("ui.document.unavailable"), ["doc-unavailable"]),
            ], { cls: ["screen-footer"] }),
          ]),
        ], {
          cls: ["screen", "pane", "doc-pane"],
          style: { width: "100%", height: "100%", minWidth: 0, minHeight: 0 },
        });
      } else if (selected.kind === "protolathe") {
        width = WIDTH.protolathe;
        const parts = protolatheParts(id, doc, selected.value, active);
        extraToolbar = parts.toolbar;
        body = parts.body;
      } else if (selected.kind === "matter_vault") {
        width = WIDTH.matter_vault;
        const parts = matterVaultParts(id, doc, selected.value, active);
        extraToolbar = parts.toolbar;
        body = parts.body;
      } else if (selected.kind === "air_alarm") {
        width = WIDTH.air_alarm;
        body = airAlarmBody(id, doc, selected.value, active);
      } else if (selected.kind === "dials") {
        width = WIDTH.dials;
        body = dialsBody(id, doc, selected.value, (state as Partial<ScriptState>).live, active);
      } else if (selected.kind === "tiling") {
        width = WIDTH.tiling;
        body = tilingBody(id, doc, selected.value, (state as Partial<ScriptState>).live, active);
      } else if (selected.kind === "status_display") {
        width = WIDTH.status_display;
        body = statusDisplayBody(id, doc, selected.value, active);
      } else if (selected.kind === "intake") {
        width = WIDTH.intake;
        // The script requests a feed. Only this viewer's roster confirms admission.
        const intake = selected.value;
        const live = intake.camera && camerasFromView(view).some((camera) => camera.key === intake.camera);
        body = intakeBody(id, doc, live ? intake : { ...intake, camera: undefined }, active);
      } else if (selected.kind === "helm") {
        width = WIDTH.helm;
        body = helmBody(id, doc, selected.value, active);
      } else if (selected.kind === "operating_computer") {
        width = WIDTH.operating_computer;
        body = operatingComputerBody(id, doc, selected.value, (state as Partial<ScriptState>).live, active);
      } else if (selected.kind === "surgery_choices") {
        width = WIDTH.surgery_choices;
        body = surgeryChoicesBody(id, doc, selected.value, active);
      } else if (selected.kind === "strip") {
        width = WIDTH.strip;
        body = stripBody(id, doc, selected.value, active);
      } else if (selected.kind === "camera_monitor") {
        const parts = cameraMonitorParts(id, doc, selected.value, view, active);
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
      } else if (selected.kind === "turbine") {
        width = WIDTH.turbine;
        const parts = turbineParts(id, doc, selected.value, active);
        extraToolbar = parts.toolbar;
        body = parts.body;
      } else if (selected.kind === "writing" && selected.value.document === "paper") {
        width = WIDTH.paper;
        body = paperBody(id, doc, selected.value, active, scope.scopeKey);
      } else if (selected.kind === "writing" && selected.value.document === "fax") {
        width = WIDTH.fax;
        body = faxBody(id, doc, selected.value, active, scope.scopeKey);
      } else if (selected.kind === "writing" && selected.value.document === "copier") {
        width = WIDTH.copier;
        body = copierBody(id, doc, selected.value, active, scope.scopeKey);
      } else if (selected.kind === "desktop") return desktopPane(id, doc, state, active, undefined, view, nestedRemoteHud);
      else if (selected.kind === "cockpit") return cockpitPane(id, doc, state, active, view, nestedRemoteHud);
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
        const data = module.script?.data;
        const powerRecord = asRecord(data);
        const power = powerRecord?.kind === "power" ? data as unknown as PowerState : undefined;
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
    const panel = panels[index];
    const fittedTitle = panel?.kind === "matter_vault" && panel.value.role === "department_lathe"
      ? scriptTitle(doc.state ?? {})
      : undefined;
    const plainScript = panel?.kind === "plain"
      || panel?.kind === "cockpit"
      || panel?.kind === "electrolyzer";
    const computerScreen = node.class?.includes("computer-screen") === true;
    const cameraMonitor = panel?.kind === "camera_monitor" ? panel.value : undefined;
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
    const researchWindow = panel?.kind === "research_console"
      ? {
          minWidth: 640,
          maximizable: true,
          width: WIDTH.research_console,
          height: 620,
        }
      : null;
    return { ...node, ...(module?.editor?.bound === true && mountedSave(node, save)
      ? { primarySave: save }
      : {}), window: {
      ...(cameraWindow
        ? { minWidth: cameraWindow.minWidth, maximizable: cameraWindow.maximizable }
        : researchWindow
          ? { minWidth: researchWindow.minWidth, maximizable: researchWindow.maximizable }
          : computerScreen
            ? { contentAspectRatio: 16 / 9, minWidth: 740, maximizable: true }
            : { fitContent: true }),
      ...(titleAsset ? { titleAsset } : {}),
      key: scope.inViewport ? remoteWindowKey(doc) : `document/${doc.id}/${doc.generation}`,
      title: tool?.name || fittedTitle || doc.title || module?.name || scriptTitle(doc.state ?? {}),
      close: `${id}/close`,
      ...(scope.inViewport ? {} : { document: doc.id, generation: doc.generation }),
      height: cameraWindow
        ? cameraWindow.height
        : researchWindow
          ? researchWindow.height
          : plainScript
            ? scriptHeight(script)
            : panel?.kind === "helm"
              ? 592
              : 520,
      width: cameraWindow
        ? cameraWindow.width
        : researchWindow
          ? researchWindow.width
          : Number(node.style?.width) || 520 } };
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
