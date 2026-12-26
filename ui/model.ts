import type { Json, UiLabel, WireUnitSpec } from "@lunatic/ui";
import type { MatterBlock, PanelDocument } from "./document-model";
import type { StaffState } from "./staff/model";
import type { StaffContactState } from "./contact/model";

export interface HoverAction {
  id: string;
  gesture: string;
  label: UiLabel;
  implement?: { sprite: string; name: UiLabel; suggested: boolean } | null;
  available: boolean;
  group: string;
  style?: string | null;
  order?: number;
  presentation_group?: string | null;
  requirements?: { label: UiLabel; sprite?: string | null; count: number }[];
  /** Second line: why a disabled row cannot run, or how an available one
   *  is invoked ("In other hand"). */
  detail?: UiLabel | null;
}

// Consumed engine projections: `crates/lunatic-client/src/ui.rs`,
// `crates/lunatic-network/src/messages/items/actions.rs`,
// `crates/lunatic-network/src/messages.rs`,
// `crates/lunatic-network/src/messages/session/round.rs`, and
// `crates/lunatic-network/src/messages/wire_primitives.rs`; the engine's
// `docs/PACK-UI.md` documents the contract.
// Compile-time shapes, never runtime validators: every reader here
// treats a field as absent rather than trusting it.
export interface ItemFill {
  sprite: string;
  color: string;
  percent?: number;
}
export interface ItemView {
  gestures?: number;
  name: string;
  sprite: string;
  fill?: ItemFill | null;
  contents?: ItemView[] | null;
}
export interface EquipmentSlot {
  id: string;
  label: string;
  quick_store: boolean;
}
export interface WireTile { x: number; y: number }
export type SeatPoint = { Index: number } | { Cell: WireTile };
export type SeatAt = SeatPoint | "FirstFit";
export interface SeatPathStep { seat: string; at: SeatPoint }
export interface SeatOwner {
  root: "Body" | { Ground: { target: number; pos: WireTile } };
  path: SeatPathStep[];
}
export type ItemSite = "Feet"
  | { Ground: { target: number; pos: WireTile } }
  | { Seat: { owner: SeatOwner; seat: string; at: SeatAt } };
export interface InventoryStoreSeat {
  owner: SeatOwner;
  seat: string;
  /** Positions correspond to the disclosed ordinal contents, in order. */
  rows: SeatPoint[];
}
export interface InventorySeats {
  graspers: string[];
  worn: string[];
  stores: InventoryStoreSeat[];
}
export interface InventoryState {
  receipt: number;
  active: number;
  hands: (ItemView | null)[];
  held: (ItemView[] | null)[];
  /** Omitted by render-only fixtures that do not exercise inventory actions. */
  seats?: InventorySeats;
  open_ground?: { target: number; pos: { x: number; y: number }; item: ItemView; contents: ItemView[] }[];
  equipment: {
    slot: number;
    item: ItemView | null;
    contents: ItemView[] | null;
  }[];
}
export interface TargetZone {
  id: string;
  label: string;
  /** `[x, y, w, h]` in the unit square of the figure. */
  rect?: [number, number, number, number] | null;
  sprite?: string | null;
  slot?: number | null;
}
export interface LogLine {
  kind?: string | null;
  channel?: string | null;
  name?: string;
  /** Names the line for as long as the log holds it. */
  sequence?: number;
  /** Shift seconds when the line was heard. */
  second?: number;
  text: string;
  /** The line was whispered; the text carries no marker. */
  whisper?: boolean;
}
export interface CharacterDraft {
  name: string;
  choices: Record<string, Json>;
}
export type PreparationIssue = "invalid_draft" | "stale" | "locked" | "allocation_failed" | "no_assignments";
export interface RoundStatus {
  round: number;
  phase: "preparing" | "playing" | "ending";
  remaining_seconds: number | null;
  ready: number;
  connected: number;
  paused: boolean;
  waiting: boolean;
  fault: PreparationIssue | null;
}
export interface PreparationDraftLimits {
  name_max_scalars: number;
  name_max_bytes: number;
  choices_max_bytes: number;
  choices_max_depth: number;
  choices_max_object_keys: number;
  choices_max_array_len: number;
  choices_max_key_bytes: number;
  choices_max_string_bytes: number;
}
export interface PreparationState {
  round: number;
  revision: number;
  draft: CharacterDraft;
  ready: boolean;
  can_edit: boolean;
  can_ready: boolean;
  issue: PreparationIssue | null;
  limits?: PreparationDraftLimits;
}
export interface ContextTarget {
  kind?: "conduit" | string;
  appearance?: string | null;
  sprite?: string | null;
  color?: string | null;
  name: string;
  name_label?: UiLabel | null;
  /** Set when this context entry originated inside an interactive remote viewport. */
  remote?: string;
  /** Set when this context entry originated inside a watch-only camera viewport. */
  watch?: string;
  /** Whether examine is permitted for a watch-camera context entry. */
  inspect?: boolean;
  generation?: number;
  target?: Json;
  conduit?: Json;
  examine?: Json;
}
export interface SpeechRow {
  /** When present, id belongs only to this watch. */
  camera?: string;
  id: number;
  sequence: number;
  channel?: string | null;
  /** Who was heard: what the lettering's color is hashed from. */
  name?: string | null;
  text: string;
  whisper?: boolean;
}
export interface RemoteGameplayView {
  active: true;
  camera: string;
  generation: number;
  label: string;
  body: boolean;
  state: GameplayView["state"];
  documents: GameplayView["documents"];
  log: GameplayView["log"];
}
export interface GameplayView {
  body: boolean;
  documents?: Record<string, PanelDocument>;
  log?: LogLine[];
  state: {
    /** Presentation only; privileged state is delivered to the staff audience. */
    staff_view?: boolean;
    round?: RoundStatus;
    preparation?: PreparationState;
    preparationPending?: boolean;
    preparationCanQueue?: boolean;
    /** Present only for an authenticated, server-approved staff audience. */
    staff?: StaffState | null;
    /** Ordinary-only private staff contact; never contains case or account data. */
    staff_contact?: StaffContactState | null;
    bodyStatus?: {
      state: { controllable: boolean; animate: boolean; label: string };
      can_respawn: boolean;
    };
    inventory?: InventoryState;
    equipment?: { slots: EquipmentSlot[] };
    targets?: { base?: string | null; zones: TargetZone[] };
    target?: { zone: number };
    throwing?: boolean;
    identity?: { you: number | null; name: string };
    vitals?: { values: { slot: number; value?: number }[] };
    readouts?: { slots: { label: string; suffix?: string; unit?: WireUnitSpec | null }[] };
    inspections?: {
      sequence: number;
      sprite?: string | null;
      /** The composed look the client minted for this receipt, when it
       *  had one: the whole entity, not its base sprite. */
      appearance?: string | null;
      title: string;
      lines: { spans: { text: string; color?: string | null }[] }[];
      matter?: MatterBlock | null;
    }[];
    /** A thing in the world is read as the composed look the client
     *  minted for it; a thing in a slot has only its own sprite. */
    effectiveBindings?: Record<string, readonly string[]>;
    /** Active interactive remote-control projection for an embedded camera viewport. */
    remote?: RemoteGameplayView | null;
    hover?: {
      /** The hovered world entity's id; null over an inventory slot. */
      entity?: number | null;
      /** Set when hovering inside an interactive remote viewport. */
      remote?: string;
      kind: string;
      name: string;
      name_label?: UiLabel | null;
      appearance?: string | null;
      sprite?: string | null;
      actions?: HoverAction[];
    };
    context?: ContextTarget[];
    progress?: { job: number; sequence: number; ms: number }[];
    speech?: SpeechRow[];
    players?: { label: string; llm_run: boolean }[];
  };
}
