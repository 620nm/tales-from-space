import type { CompassSlot, Json, Tone, UiBitmapNode, UiLabel, UnlockFeed } from "@lunatic/ui";

// Consumed document fields: lunatic crates/lunatic-server/src/sim/ui/settings.rs
// (`to_json`, `push_json`), ui/settings/files.rs,
// crates/lunatic-network/src/messages/matter.rs and
// crates/lunatic-core/src/matter_contents.rs; docs/tgui/documents.md.
export interface DocumentIdentity {
  id: number;
  generation: number;
  title: string;
  owner_sprite?: string;
}
// A provider writes `state`; every reader here treats it as absent or
// incomplete rather than trusting the shape below.
export type PanelDocument = DocumentIdentity & {
  state?: Partial<DocumentState>;
  unlockFeed?: UnlockFeed;
};
export type DocumentState = ScriptState | ModuleState;

export interface WritingFragment {
  text: string;
  style?: { font_family?: string; color?: string; weight?: number };
}
export interface PaperState {
  document: "paper";
  status?: number;
  revision?: number;
  name?: string;
  committed?: WritingFragment[];
  draft?: string;
  writer_style?: WritingFragment["style"];
}
export interface FaxDirectoryEntry {
  id?: string;
  name?: string;
  address?: string;
  online?: boolean;
}
export interface FaxState {
  document: "fax";
  status?: number;
  name?: string;
  address?: string;
  device_link?: string;
  powered?: boolean;
  advertised?: boolean;
  toner?: number;
  paper?: number;
  loadedpaper?: WritingFragment[] | null;
  directory?: FaxDirectoryEntry[];
  directory_more?: boolean;
  directory_page?: number;
  target?: string | null;
  confirming?: boolean;
  refusal?: UiLabel | null;
  busy?: boolean;
  progress?: number;
}
export interface CopierState {
  document: "copier";
  status?: number;
  name?: string;
  powered?: boolean;
  original?: WritingFragment[] | null;
  count?: number;
  mode?: "bw" | "color" | string;
  paper?: number;
  toner?: number;
  busy?: boolean;
  progress?: number;
  failed?: boolean;
  reason?: string;
}
/** One visible access point row reported inside a device's network snapshot. */
export interface NetworkHubRow {
  mac?: string;
  name?: string;
  distance?: number;
  online?: boolean;
  rooted?: boolean;
  locked?: boolean;
  connected?: boolean;
  available?: boolean;
  refusal?: string | null;
}

/** Unified networking view streamed by embedded systems and laptops. */
export interface DeviceNetworkView {
  mac?: string | null;
  state?: string;
  online?: boolean;
  parent_mac?: string | null;
  parent_name?: string | null;
  auto_discover?: boolean;
  hardwired?: boolean;
  can_manage?: boolean;
  hubs?: NetworkHubRow[];
}

/** The turbine console's view (content/lib/power/turbine_console.luau). */
export interface TurbineCandidate {
  mac?: string;
  name?: string;
  selected?: boolean;
}
export interface TurbineState {
  kind: "turbine";
  linked?: boolean;
  selected?: string;
  available?: boolean;
  candidates?: TurbineCandidate[];
  connected?: boolean;
  active?: boolean;
  rpm?: number;
  power_w?: number;
  integrity?: number;
  max_rpm?: number;
  max_temperature_k?: number;
  intake_k?: number;
  intake?: number;
  network?: DeviceNetworkView;
}

/** One selectable camera endpoint on the connected device network. */
export interface CameraMonitorOption {
  mac: string;
  name: string;
}

/** One pane inside a security camera console or `camera_monitor.app` window. */
export interface CameraMonitorPane {
  pane_id: number;
  key: string;
  mac?: string | null;
  label?: string | null;
  online?: boolean;
  color?: boolean;
  sound?: boolean;
  visible_chat?: boolean;
  inspect?: boolean;
  context_menu?: boolean;
}

/** Security camera monitor view (content/lib/security/camera_console_view.luau). */
export interface CameraMonitorState {
  kind: "camera_monitor";
  source_mode?: "embedded" | "remote_app" | string;
  network_online?: boolean;
  self_mac?: string;
  privileged?: boolean;
  max_panes?: number;
  allow_fullscreen?: boolean;
  cameras?: CameraMonitorOption[];
  panes?: CameraMonitorPane[];
  network?: DeviceNetworkView;
  clients?: { mac?: string; name?: string; kind?: string; user_name?: string | null; connected_tick?: number }[];
  history?: { tick?: number; actor_kind?: string; actor_name?: string | null; action?: string; detail?: string | null }[];
}

/** The LAYOUT a module list asks for; never a renderer, never an act. */
export type Presentation =
  | "modules"
  | "visual_choices"
  | "choices"
  | "panes";

/** A pack-owned shelf window's view (`content/lib/vending.luau`). */
export interface ShelfProduct {
  item: string;
  label: string;
  sprite?: string | null;
  category?: string | null;
  stock: number;
}
export interface ShelfState {
  kind: "shelf";
  notice?: string | null;
  products?: ShelfProduct[];
}

/** A pack-owned material build window's view (`content/lib/material_build.luau`). */
export interface BuildRecipe {
  item?: string;
  recipe: string;
  sprite?: string | null;
  have: number;
  cost: number;
  secs: number;
  craft_yield?: number;
}
export interface BuildState {
  kind: "build";
  material?: string;
  armed?: string;
  recipes?: BuildRecipe[];
}
export interface ScriptState {
  document: "script";
  channel?: string | null;
  include_native?: boolean;
  status?: number;
  data: Json;
  actions: { id: string; input: number }[];
  /** Declared native properties the engine streams beside `data`, by key;
   *  absent while the reader may not act (engine `docs/pack-ui/server.md`). */
  live?: Record<string, LiveProperty>;
  /** Linked endpoints' remote live properties streamed under `live.linked`. */
  linked?: LinkedLiveEntry[];
}
/** One linked endpoint's remote live properties (`live.linked`). */
export interface LinkedLiveEntry {
  address: string;
  name: string;
  sprite?: string | null;
  online: boolean;
  live: Record<string, LiveProperty>;
}
/** One streamed property: a switch, a bounded number, one option word, a
 *  set of option words (with display names, group headings, and optional
 *  swatch colors), a read-only reading, or a structured matter body. */
export type LiveProperty =
  | { kind: "bool"; value: boolean }
  | { kind: "number"; value: number; min: number; max?: number | null; step?: number | null; decimals?: number | null }
  | { kind: "choice"; value: string; options: string[] }
  | { kind: "key_set"; value: string[]; options: string[]; names: string[]; groups: (string | null)[]; colors?: (string | null)[] }
  | { kind: "reading"; value: Json }
  | { kind: "entities"; value: NearbyEntity[] }
  | { kind: "matter"; value: LiveMatter | null };
/** Structured read-only matter body streamed under a `Matter` live property. */
export type LiveMatter = Omit<MatterBlock, "section">;
export interface NearbyReadout {
  id: string;
  label: string;
  value: number;
}
export interface NearbyFluid {
  liters: number;
  leak_liters_per_s: number;
}
export interface NearbyWorn {
  slot: string;
  proto: string;
}
export interface NearbySocket {
  id: string;
  tags: string[];
  requires: string[];
  seated: boolean;
  organ?: string | null;
  name?: string | null;
  damaged: boolean;
  failing: boolean;
}
export interface NearbyPart {
  zone: string;
  label: string;
  present: boolean;
  flags: string[];
  tags: string[];
  leak_rate: number;
  sockets: NearbySocket[];
}
export interface NearbyBody {
  label: string;
  animate: boolean;
  controllable: boolean;
  readouts: NearbyReadout[];
  fluid?: NearbyFluid | null;
  worn: NearbyWorn[];
  parts: NearbyPart[];
}
export interface NearbyEntity {
  kind: string;
  tile: { x: number; y: number };
  self: boolean;
  proto: string;
  name: string;
  state?: string | null;
  posture?: string | null;
  body?: NearbyBody | null;
}
export interface OperatingComputerOp {
  id: string;
  recommended_tool: string;
  part_any?: string[] | null;
  part_none?: string[] | null;
  target_zone?: string | null;
  non_chest?: boolean | null;
  requires_head_bone_sawed?: boolean | null;
  missing_part?: boolean | null;
  needs_damage?: "brute" | "burn" | null;
  requires?: string[] | null;
  any?: string[] | null;
  blocked?: string[] | null;
  ignore_clothes?: boolean;
  self_only?: boolean;
  dead_only?: boolean;
  organ?: "insert" | "remove" | "repair" | null;
  organ_tag?: string | null;
  organ_any?: string[] | null;
  organ_none?: string[] | null;
  limb?: "amputate" | "attach" | null;
  revival?: "organic" | "mechanic" | null;
}
export interface OperatingComputerZone {
  id: string;
  label: string;
}
export interface OperatingComputerState {
  kind: "operating_computer";
  zone?: string;
  zones?: OperatingComputerZone[];
  ops?: OperatingComputerOp[];
  covers?: Record<string, string[]>;
}
export interface SurgeryChoice {
  id: string;
  op: string;
  socket?: string | null;
  organ_name?: string | null;
}
export interface SurgeryChoicesState {
  kind: "surgery_choices";
  patient?: string;
  zone?: string;
  zone_label?: string;
  choices?: SurgeryChoice[];
}
/** Portable gas canister or liquid dewar view (content/lib/vessel_panel.luau). */
export interface CanisterState {
  kind: "canister";
  liquid?: boolean;
}
/** Stationary tank or chamber reservoir view (content/lib/vessel_panel.luau). */
export interface TankState {
  kind: "tank";
  /** The side of a chamber's back mouth (`content/lib/process/pipe_sides.luau`). */
  back?: Side;
  actions?: ModuleScriptAction[];
}
/** A compass side, for a machine with a pipe mouth at its back and its front. */
export type Side = "north" | "east" | "south" | "west";
export const OPPOSITE: Readonly<Record<Side, Side>> = { north: "south", east: "west", south: "north", west: "east" };
/** Portable breathing tank view (content/lib/breathing.luau). */
export interface HeldTankState {
  kind: "held_tank";
  internals?: boolean;
}
/** Pipe flow meter view (content/lib/vessel_panel.luau). */
export interface MeterState {
  kind: "meter";
}
export type VesselPanelState = CanisterState | TankState | HeldTankState | MeterState;
/** One dial row carried on a pack-owned dock view (`content/lib/dock_panel.luau`). */
export interface DockDialState {
  value: number;
  min: number;
  max?: number;
  step?: number;
  decimals?: number;
}
/** One substance button on a pack-owned dispenser shelf. */
export interface DockShelfEntry {
  key: string;
  name: string;
  rest_phase: string;
}
/** Wall-mounted shower configuration view (`content/lib/radiation/shower_control.luau`). */
export interface ShowerPanelState {
  kind: "shower";
  on: boolean;
  wet: boolean;
  supply_c?: number | null;
  powered: boolean;
  flow_lpm: number;
  flow_min: number;
  flow_max: number;
  heater_on: boolean;
  temp_c: number;
  temp_min: number;
  temp_max: number;
}
/** Dock machine view: plain slot, thermostat, flow dock, or substance mint. */
export interface DockPanelState {
  kind: "dock";
  mode: "slot" | "thermostat" | "flow_dock" | "mint";
  /** A flow dock's condition: `module.flow_dock.status.<word>`. */
  status?: string;
  /** The side of a flow dock's back mouth. */
  back?: Side;
  on?: boolean;
  target_k?: DockDialState;
  amount?: DockDialState;
  shelf?: DockShelfEntry[];
  actions?: ModuleScriptAction[];
}
/** The electrolyzer's view (`content/lib/process/electrolyzer.luau`). */
export interface ElectrolyzerState {
  kind: "electrolyzer";
  status: string;
  fault: boolean;
  bay_open: boolean;
  draw_w: number;
  water_mol_per_s: number;
  back: Side;
  actions: ModuleScriptAction[];
}
export interface ServerRackDepartment {
  id: string;
  hex: string;
  label_key: string;
}
export interface ServerRackBay {
  bay: number;
  occupied: boolean;
  name?: string | null;
  dept?: string | null;
  dept_hex?: string | null;
  clock?: number | null;
  effective_pct?: number | null;
  efficiency_pct?: number | null;
  ai_share?: number | null;
  last_changer?: string | null;
  fraction?: number | null;
  on?: boolean | null;
  tripped?: boolean | null;
  temp_c?: number | null;
  requested_w?: number | null;
  delivered_w?: number | null;
  led_hex?: string | null;
  led_blink?: boolean | null;
  heat_throttled?: boolean | null;
  power_throttled?: boolean | null;
}
export interface ServerRackState {
  kind: "server_rack";
  demand_w: number;
  delivered_w: number;
  satisfaction: number;
  powered: boolean;
  heat_sink: "none" | "room" | "pipe";
  linked_core_mac?: string | null;
  departments: ServerRackDepartment[];
  bays: ServerRackBay[];
}
export interface ResearchConsoleLabels {
  refresh?: UiLabel;
  unlock?: UiLabel;
}
/** One queued research request entry (`content/lib/research/queue.luau`). */
export interface ResearchQueueEntry {
  id: number;
  node: string;
  node_label?: UiLabel;
  dept: string;
  dept_hex?: string;
  dept_label?: UiLabel;
  requester: string;
  status: "pending" | "waiting" | "refused" | "closed" | "unlocked" | string;
  status_label?: UiLabel;
  approved?: boolean;
  reason?: string | null;
  reason_label?: UiLabel | null;
  missing?: string[];
  missing_labels?: UiLabel[];
  active_index?: number | null;
  active_count?: number | null;
}
/** Station research console view (`content/lib/research/console.luau`). */
export interface ResearchConsoleState {
  kind: "research_console";
  title?: UiLabel;
  powered?: boolean;
  network_online?: boolean;
  connected?: boolean;
  can_unlock?: boolean;
  disk_loaded?: boolean;
  can_manage_queue?: boolean;
  rd_present?: boolean;
  requestable_depts?: string[];
  queue?: ResearchQueueEntry[];
  core_mac?: string | null;
  core_name?: string | null;
  tree_id?: string;
  perspective?: string;
  view_mode?: "station" | "ai_inspector";
  ai_present?: boolean;
  ai_mac?: string | null;
  palette?: Record<string, string>;
  status?: UiLabel;
  refusal?: string | null;
  refusal_label?: UiLabel | null;
  labels?: ResearchConsoleLabels;
}
/** One available design row streamed by `content/lib/research/protolathe.luau`. */
export interface ProtolatheDesign {
  id: string;
  item: string;
  category: string;
  sprite?: string | null;
  label_key: string;
  tier: number;
  print_seconds: number;
  requires_word?: string | null;
}
/** One queued or active print job streamed by `content/lib/research/protolathe.luau`. */
export interface ProtolatheQueueItem {
  id: number;
  design_id: string;
  item: string;
  sprite?: string | null;
  label_key: string;
  active: boolean;
  print_seconds: number;
}
/** Research protolathe view (`content/lib/research/protolathe.luau`). */
export interface ProtolatheState {
  kind: "protolathe";
  title?: UiLabel;
  powered?: boolean;
  panel_open?: boolean;
  network_online?: boolean;
  connected?: boolean;
  synced?: boolean;
  core_mac?: string | null;
  core_name?: string | null;
  status?: UiLabel;
  printing?: boolean;
  queue_cap?: number;
  queue?: ProtolatheQueueItem[];
  categories?: string[];
  designs?: ProtolatheDesign[];
  notice?: string | null;
  notice_label?: UiLabel | null;
  refusal?: string | null;
  refusal_label?: UiLabel | null;
}
/** Local sheet inventories and the shared matter vault. */
export interface MatterVaultView {
  kind: "matter_vault";
  role: "matter_lockbox" | "matter_conveyor" | "department_lathe" | "protolathe" | "recycler";
  title: UiLabel;
  status: UiLabel;
  notice?: UiLabel;
  powered: boolean;
  connected: boolean;
  queued: number;
  used: number;
  capacity: number;
  left: number;
  right: number;
  charge_j?: number;
  capacity_j?: number;
  materials: {
    id: string;
    sprite: string;
    label: UiLabel;
    local_count: number;
    vault_count: number;
  }[];
  designs: {
    id: string;
    sprite: string;
    label: UiLabel;
    material_id: string;
    material: UiLabel;
    cost: number;
  }[];
}
/** The pyrolyzer's view (`content/lib/process/pyrolyzer.luau`). */
export interface PyrolyzerState {
  kind: "pyrolyzer";
  feed?: "naphtha" | "methane" | "tholin_slurry";
  carbon_limit_mol: number;
  hot_spot_k: number;
  status:
    | "off"
    | "panel_open"
    | "destroyed"
    | "bay_open"
    | "standby"
    | "waiting"
    | "heating"
    | "cracking"
    | "outlet_blocked"
    | "drawer_full";
  bay_open: boolean;
  back: Side;
  target_k: DockDialState & { max: number };
  actions?: ModuleScriptAction[];
}
/** The handheld gas/matter analyzer's modal view (`content/items/piping/analyzer.luau`). */
export interface AnalyzerState {
  kind: "analyzer";
  target_name?: string | UiLabel | null;
  target?: string | UiLabel | null;
  target_sprite?: string | null;
  sprite?: string | null;
  target_kind?: string | UiLabel | null;
  target_layer?: string | null;
  location?: string | UiLabel | null;
  pressure_kpa?: number | null;
  matter?: MatterBlock | LiveMatter | null;
  empty?: boolean;
  notice?: string | UiLabel | null;
}
/** The scrubber window's view (content/lib/scrubber_panel.luau). */
export interface ScrubberState {
  kind: "scrubber";
  liquid?: boolean;
}
/** A pipe-network machine's panel view (content/lib/pipe_panel.luau). */
export interface PipePanelState {
  kind: "pipe";
  machine: string;
}
/** Words an air alarm's view sends: a bare catalog key, or a typed label where
 *  they carry a reading. */
export type AirAlarmWord = string | UiLabel;
export interface AirAlarmReadout {
  label: AirAlarmWord;
  value: AirAlarmWord;
  tone: Tone;
}
export interface AirAlarmGas {
  label: AirAlarmWord;
  kpa: number;
  /** Of all the gas on the tile, 0 to 1. */
  share: number;
  tone: Tone;
}
/** A fixture whose tile reads badly. Its name is the players'. */
export interface AirAlarmSource {
  address: string;
  name: string;
  level: "warning" | "hazard";
  tone: Tone;
  causes: AirAlarmWord[];
  kpa: number;
  kelvin: number;
}
/** One limit; off, `value` is where it starts when it is turned on. */
export interface AirAlarmBound {
  on: boolean;
  value: number;
  stock?: number;
}
/** One metric's four bounds in their fixed order, low danger to high. */
export interface AirAlarmLimit {
  metric: string;
  label: AirAlarmWord;
  unit: "kpa" | "k";
  min: number;
  max: number;
  step: number;
  decimals: number;
  changed: boolean;
  bookmarks: { value: number; label: AirAlarmWord }[];
  bounds: AirAlarmBound[];
}
export interface AirAlarmAction {
  key: string;
  label: AirAlarmWord;
  input_label?: AirAlarmWord;
  max_length?: number;
}
/** An air alarm's view (content/lib/atmos/air_alarm_panel.luau). A locked one
 *  carries its readings and no limits or actions. */
export interface AirAlarmState {
  kind: "air_alarm";
  locked: boolean;
  online: boolean;
  mode: string;
  preset: string;
  preset_label?: AirAlarmWord;
  manual_alarm: boolean;
  program_faulted: boolean;
  area?: string | null;
  readouts?: AirAlarmReadout[];
  gases?: AirAlarmGas[];
  /** Gases left out of `gases`. */
  more_gases?: number;
  sources?: AirAlarmSource[];
  limits?: AirAlarmLimit[];
  bound_labels?: Record<string, AirAlarmWord>;
  actions?: AirAlarmAction[];
}
/** A ceiling light's view (content/lib/light_page.luau `LightView`). */
export interface LightPageState {
  color: string;
  /** Whole percent, as set. */
  brightness: number;
  source: "grid" | "store" | "none";
  watts: number;
  socket: "ok" | "empty" | "broken" | "burned";
  faulted: boolean;
}
/** One option in a pack-owned dial window (content/lib/dial_panel.luau). */
export interface DialOptionView {
  value: string;
  label: string;
  icon?: string;
  group?: string;
  color?: string;
  slot?: CompassSlot;
  short_label?: string;
}
export type DialLayout = "grid" | "compass";
export interface DialSpecView {
  key: string;
  label: string;
  options: DialOptionView[];
  direct?: boolean;
  layout?: DialLayout;
}
export interface DialsState {
  kind: "dials";
  dials: DialSpecView[];
}
export interface TilingSetView {
  value: string;
  id: string;
  label: string;
}
export interface TilingKindView {
  value: string;
  id: string;
  label: string;
  previews?: Record<string, string>;
}
export interface TilingPaintView {
  value: string;
  id: string;
  label: string;
  swatch: string;
}
export interface TilingSlotView {
  value: string;
  slot: CompassSlot;
  label: string;
  short_label: string;
}
export interface TilingLayerView {
  value: string;
  id: string;
  label: string;
}
export interface TilingRtdInfo {
  matter: number;
  max_matter: number;
  copied_decals: number;
}
/** Shared tiling menu view (`content/lib/tiling_menu.luau`) for RTD, floor_tile, and catwalk_tile. */
export interface TilingState {
  kind: "tiling";
  mode: "rtd" | "tile" | "catwalk";
  sets: TilingSetView[];
  kinds: TilingKindView[];
  paints: TilingPaintView[];
  slots: TilingSlotView[];
  valid_dirs: Record<string, CompassSlot[]>;
  layers: TilingLayerView[];
  rtd?: TilingRtdInfo;
  material?: string;
  armed?: string;
  recipes?: BuildRecipe[];
  count?: number;
}
/** The status display panel's view (content/fixtures/status_display.luau). */
export interface StatusDisplayState {
  kind: "status_display";
  line1?: string;
  line2?: string;
}
/** The intake head, its hand winch and the disclosed sensor return. */
export interface IntakeState {
  kind: "intake";
  depth: number;
  depth_m: number;
  level: number;
  travel: "idle" | "up" | "down";
  automatic: boolean;
  can_lower: boolean;
  can_raise: boolean;
  reason?: "no_void" | "floor" | "limit" | "occupied" | "open" | "stalled";
  powered: boolean;
  on: boolean;
  blocked: boolean;
  service: 1 | 5 | 9;
  rate_lps: number;
  line_kpa?: number;
  camera?: string;
  sonar?: string;
}
/** The helm of a ship somebody steers (content/lib/shuttles/helm.luau). */
/** Tiles of a ship's own map. */
export interface HelmArea {
  x: number;
  y: number;
  width: number;
  height: number;
}
export interface HelmState {
  kind: "helm";
  /** On its way down to a tile: the keys and the height wait. */
  setting_down?: boolean;
  /** The outside picture, drawn in the panel itself. */
  camera?: string;
  steering?: boolean;
  speed?: number;
  climbing?: number;
  reason?: string;
  /** At rest: `free` to set down below, or the first thing against it. */
  site?: string;
  site_side?: string;
  /** Levels over the ground, in halves. */
  level?: number;
  /** While it comes down on a tile. */
  landing_seconds?: number;
  /** The deck on the ship's own map, which the picture leaves out. */
  deck?: HelmArea[];
  /** What of it is blocked below. */
  blocked?: HelmArea[];
  /** The level of the map below on which the ship would stand. */
  ground_level?: number;
  /** Changes every second, for the outline to pulse with. */
  beat?: boolean;
  /** It stops, and then sets down. */
  waits?: boolean;
}
/** One pack-declared button or bounded text input attached to a native module
 *  panel (`content/lib/native_panel.luau`). */
export interface ModuleScriptAction {
  key: string;
  label: UiLabel;
  input_label?: UiLabel;
  max_length?: number;
}
/** One fitted component socket streamed under the `parts` live property. */
export interface PartSlotReading {
  name: string;
  item: string;
  tier: number;
  efficiency: number;
}
/** The power bridge window's view (content/lib/power/power_panel.luau). */
export interface PowerState {
  kind: "power";
  gravity_controls?: boolean;
}
/** One equipment slot row in the cross-body strip window (content/lib/strip.luau). */
export interface StripSlotRow {
  slot: string;
  label: string;
  state: "covered" | "empty" | "worn" | "dress" | "removing" | "dressing";
  item?: string;
  enabled?: boolean;
}
/** The cross-body strip window's view (content/lib/strip.luau). */
export interface StripState {
  kind: "strip";
  wearer?: string;
  busy?: boolean;
  slots?: StripSlotRow[];
}
/** The node a row is about; `online` is null once the member is gone. */
export interface Subject {
  name: string;
  address: string;
  online?: boolean | null;
  sprite?: string | null;
  state?: UiLabel | null;
  interface?: SubjectInterface;
}
/** One installed network interface, ordered within its host's panel group. */
export interface SubjectInterface {
  name: string;
  /** Opaque identity shared only by this host's interfaces in the panel. */
  group: string;
  index: number;
}
export interface Readout {
  section?: UiLabel | null;
  label: UiLabel;
  value: Json;
  tone?: string | null;
  subject?: Subject | null;
}
export interface Toggle {
  label: UiLabel;
  on: boolean;
  on_text: UiLabel;
  off_text: UiLabel;
  field: string;
  option?: string | null;
  icon?: string | null;
  group?: string | null;
  color?: string | null;
  section?: UiLabel | null;
  subject?: Subject | null;
  /** Listed without a press; absent on every ordinary row. */
  unavailable?: UiLabel | null;
}
/** A list the reader may rearrange, by the names of its items as they stand. */
export interface OrderOffer {
  field: string;
  items: string[];
}
/** The document's own node on its network (engine `link` key). */
export interface LinkIdentity {
  address: string;
  state: UiLabel;
  online: boolean;
}
/** The reader's last refused act, until their next act (engine `refusal`). */
export interface Refusal {
  serial: number;
  text: UiLabel;
}
export interface ModuleState {
  save_ack?: { request: string; binding: string; uid: number; revision: number };
  document: "modules";
  channel?: string | null;
  include_native?: boolean;
  status?: number;
  presentation?: Presentation;
  script?: Pick<ScriptState, "data" | "actions" | "live" | "linked" | "channel">;
  owner_sprite?: string;
  name?: string;
  link?: LinkIdentity | null;
  refusal?: Refusal | null;
  readouts?: Readout[];
  toggles?: Toggle[];
  orders?: OrderOffer[];
  stores?: StoreRow[];
  media_slot?: UiLabel | null;
  /** The same for a contact's held tool: absent where it has no slot. */
  tool_media_slot?: UiLabel | null;
  files?: FileRow[];
  /** A contact workspace over a shut link lock: only the link rows ride. */
  contact_locked?: boolean;
  /** Creatable extensions per WRITABLE side (`host`/`media`/`contact`); a create
   *  names where it lands as `<side>:<ext>` (engine files module). */
  create?: Record<string, string[]>;
  /** The machine's program slots, one row per declared slot
   *  (engine `program_slots` key; absent when the prototype declares none). */
  program_slots?: ProgramSlotRowState[];
  open?: OpenFile | null;
  editor?: EditorState | null;
}

export type MatterPhase = "gas" | "liquid" | "solid" | "suspended";
export interface MatterRow {
  key: string;
  name: string;
  color?: string | null;
  moles: number;
  measure: number;
  mass_g: number;
}
export interface MatterStateBlock {
  phase: MatterPhase;
  moles: number;
  measure: number;
  mass_g: number;
  rows?: MatterRow[];
}
export interface MatterBlock {
  section?: UiLabel | null;
  volume_l: number;
  headspace_l: number;
  temperature_k: number;
  sealed?: boolean | null;
  states?: MatterStateBlock[];
}
export interface StoreRow {
  binding: string;
  /** The side token acts name: `host`, `media`, `tool_host`, `tool_media`. */
  key?: string;
  /** Whose store: the document's target or a contact's held tool. */
  owner?: "target" | "tool";
  /** Which of that owner's stores: its own (A:) or its slot's (B:). */
  drive?: "host" | "media";
  label: UiLabel;
  used: number;
  capacity: number;
  count: number;
  count_cap: number;
  append_only?: boolean;
}
export interface FileRow {
  binding: string;
  store: string;
  uid: number;
  name: string;
  ext: string;
  size: number;
  open?: boolean;
  fixed?: boolean;
}
export interface OpenFile {
  binding: string;
  store: string;
  uid: number;
  name: string;
  ext: string;
  body: string;
  revision: number;
  reader_output?: FileReaderOutput;
  cap?: number;
  fragments?: FileFragment[];
}
export type FileReaderOutput = Pick<UiBitmapNode, "width" | "height" | "palette" | "pixels">;
export interface FileFragment {
  start_byte?: number;
  end_byte?: number;
  text: string;
  style?: { font_family?: string; color?: string; weight?: number };
}
/** The editing surface of the open source/text entry (engine `editor`
 *  module), a TOP-LEVEL document key beside `open`; absent means the
 *  plain body view of today. */
export interface EditorState {
  body: string;
  read_only: boolean;
  byte_budget: number;
  markers: EditorMarker[];
  revision: number;
  bound: boolean;
}
export interface EditorMarker {
  line?: number;
  message: string;
}
/** One panes row: slot id, loaded file and uid, counters, typed state label,
 *  and how it stands to what it started with (engine `docs/tgui/editor.md`). */
export interface ProgramSlotRowState {
  id: string;
  file?: string | null;
  uid?: number | null;
  runs?: number;
  faults?: number;
  state?: UiLabel | null;
  /** The `name.ext` the slot started with; null for one that started empty. */
  stock: string | null;
  /** It runs something other than its stock program, or nothing. */
  altered: boolean;
  /** The host file a factory reset writes, by `FileRow.uid`, whatever it is now
   *  called; null once that file is gone. */
  stock_uid?: number | null;
  /** Only while the altered program's own file is the open one. */
  changes?: ProgramChange[];
  /** Lines were left out of `changes`. */
  changes_truncated?: boolean;
}
/** One run of changed lines: where it starts in each text, counted from 1,
 *  and the lines each has there with their own line breaks. */
export interface ProgramChange {
  stock_line: number;
  line: number;
  removed: string[];
  added: string[];
}
