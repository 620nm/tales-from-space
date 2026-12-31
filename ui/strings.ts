// Every word this package writes, as the catalog key it comes out of.
// The words live in `locale/<tag>.json`; an unrendered key answers with
// itself, which is visible rather than blank (docs/localization/catalogs.md).
// Server-authored UiLabel values use the SDK resolver in `labels.ts`.
import type { WorldHoldStage } from "@lunatic/ui";
import { scoped, t } from "@lunatic/ui";

/** This mod's namespace, bound once: `tfs("ui.tray.drop")`. */
export const tfs = scoped("lunatic/tfs");
/** The words of a whole catalog key a script sent. */
export const word = (key: string): string => t(key);

export const CLOSE_MARK = tfs("ui.chrome.close_mark");

// Lobby and the body a session is left with.
export const LOBBY_TITLE = tfs("ui.lobby.title");
export const LOBBY_HINT = tfs("ui.lobby.hint");
export const RESPAWN = tfs("ui.lobby.respawn");
export const BODY_TITLE = tfs("ui.lobby.condition");

// Comms.
export const CHAT_TITLE = tfs("ui.comms.title");
export const CHAT_EMPTY = tfs("ui.comms.empty");
export const CHAT_ALL = tfs("ui.comms.tab_all");
export const CHAT_LOCAL = tfs("ui.comms.tab_local");
export const CHAT_RADIO = tfs("ui.comms.tab_radio");
export const CHAT_SYSTEM = tfs("ui.comms.tab_system");
export const CHAT_HISTORY = tfs("ui.comms.history");
export const CHAT_SAY = tfs("ui.comms.say");

// The tray.
export const HANDS = tfs("ui.tray.hands");
export const WORN = tfs("ui.tray.worn");
export const SWAP = tfs("ui.tray.swap");
export const DROP = tfs("ui.tray.drop");
export const USE = tfs("ui.tray.use");
export const USE_OTHER = tfs("ui.tray.use_other");
export const EQUIP = tfs("ui.tray.equip");
export const THROW = tfs("ui.tray.throw");
export const THROWING = tfs("ui.tray.throwing");
export const OPEN = tfs("ui.tray.open");
export const STORAGE = tfs("ui.tray.storage");
export const STORE_HELD = tfs("ui.tray.store_held");
export const TAKE_OFF = tfs("ui.tray.take_off");
export const TARGET = tfs("ui.tray.target");
export const NO_READING = tfs("ui.tray.no_reading");

// Looking.
export const TILE_TITLE = tfs("ui.look.tile");
export const NOTHING_MORE = tfs("ui.look.nothing_more");

// Documents.
export const NO_FILE_OPEN = tfs("ui.files.none_open");
export const MEDIA = tfs("ui.files.media");
export const EJECT = tfs("ui.files.eject");
export const COPY = tfs("ui.files.copy");
export const DELETE = tfs("ui.files.delete");
export const RENAME = tfs("ui.files.rename");
export const SAVE = tfs("ui.files.save");
export const REVERT = tfs("ui.files.revert");
export const CONFLICT = tfs("ui.files.conflict");
export const MARKERS_CLEAR = tfs("ui.files.markers_clear");
export const STOCK = tfs("ui.shelf.stock");
export const VEND = tfs("ui.shelf.vend");
export const ARM = tfs("ui.shelf.arm");
export const ARMED = tfs("ui.shelf.armed");
export const CRAFT = tfs("ui.shelf.craft");
export const SEAL = tfs("ui.matter.seal");
export const SEALED = tfs("ui.matter.sealed");
export const OPEN_SHELL = tfs("ui.matter.open");
export const SHELL = tfs("ui.matter.shell");
export const HEADSPACE = tfs("ui.matter.headspace");
export const TEMPERATURE = tfs("ui.matter.temperature");
export const SET = tfs("ui.module.set");
export const MIN = tfs("ui.module.min");
export const LOWER = tfs("ui.module.lower");
export const RAISE = tfs("ui.module.raise");
export const MAX = tfs("ui.module.max");
export const SLIDER_WATER_FREEZE = tfs("ui.slider.bookmark.water_freeze");
export const SLIDER_WATER_BOIL = tfs("ui.slider.bookmark.water_boil");
export const SLIDER_ONE_ATM = tfs("ui.slider.bookmark.one_atm");

export const hand = (index: number): string =>
  tfs("ui.tray.hand", { index: index + 1 });
// A 40px square holds one short word. A wrapped name climbs over the
// sprite it belongs to, so the tray cuts rather than wraps.
export const short = (text: string, limit = 10): string =>
  text.length > limit ? `${text.slice(0, limit - 1)}…` : text;
export const storageTitle = (label: string): string =>
  tfs("ui.tray.storage_of", { label });
export const extension = (ext: string): string => tfs("ui.files.extension", { ext });
export const UNLOAD = tfs("ui.files.unload");
export const PROGRAM = tfs("ui.files.program");
export const programLoad = (file: string): string =>
  tfs("ui.files.program_load", { file });
export const programStats = (runs: number, faults: number): string =>
  tfs("ui.files.program_stats", { runs, faults });
export const PROGRAM_STOCK = tfs("ui.files.program_stock");
export const programAltered = (file: string): string =>
  tfs("ui.files.program_altered", { file });
export const programStopped = (file: string): string =>
  tfs("ui.files.program_stopped", { file });
export const PROGRAM_COMPARE = tfs("ui.files.program_compare");
export const PROGRAM_COMPARE_HIDE = tfs("ui.files.program_compare_hide");
export const programDiffStock = (line: number): string =>
  tfs("ui.files.program_diff_stock", { line });
export const programDiffRunning = (line: number): string =>
  tfs("ui.files.program_diff_running", { line });
export const PROGRAM_DIFF_NONE = tfs("ui.files.program_diff_none");
export const PROGRAM_DIFF_CUT = tfs("ui.files.program_diff_cut");
export const PROGRAM_RESET = tfs("ui.files.program_reset");
export const programResetTitle = (slot: string): string =>
  tfs("ui.files.program_reset_title", { slot });
export const programResetDetail = (file: string): string =>
  tfs("ui.files.program_reset_detail", { file });
export const programResetElsewhere = (file: string): string =>
  tfs("ui.files.program_reset_elsewhere", { file });
export const fileName = (name: string, ext: string): string =>
  tfs("ui.files.name", { name, ext });
export const fileTitle = (name: string, ext: string, dirty: boolean): string =>
  tfs(dirty ? "ui.files.name_modified" : "ui.files.name", { name, ext });
export const bytes = (size: number): string => tfs("ui.files.bytes", { size });
export const marker = (line: number | undefined, message: string): string =>
  line === undefined
    ? tfs("ui.files.marker", { message })
    : tfs("ui.files.marker_at", { line, message });
export const byteBudget = (budget: number): string =>
  tfs("ui.files.byte_budget", { budget });
export const storeUse = (
  used: number,
  capacity: number,
  count: number,
  cap: number,
): string => tfs("ui.files.store_use", { used, capacity, count, cap });
export const crewCount = (taken: number, cap: number | null): string =>
  cap === null
    ? tfs("ui.crew.count_unlimited", { taken })
    : tfs("ui.crew.count", { taken, cap });
export const recipeCost = (have: number, cost: number, secs: number): string =>
  tfs("ui.shelf.recipe", { have, cost, secs });
export const range = (min: string, max: string, unit: string): string =>
  unit
    ? tfs("ui.module.range_unit", { min, max, unit })
    : tfs("ui.module.range", { min, max });
/** A one-sided range: only a floor, or only a ceiling. */
export const rangeFrom = (min: string, unit: string): string =>
  unit ? tfs("ui.module.range_from_unit", { min, unit }) : tfs("ui.module.range_from", { min });
export const rangeTo = (max: string, unit: string): string =>
  unit ? tfs("ui.module.range_to_unit", { max, unit }) : tfs("ui.module.range_to", { max });
export const channel = (name: string): string =>
  tfs("ui.comms.channel", { name });
export const speaker = (name: string): string =>
  tfs("ui.comms.speaker", { name });
// A clock face, not a number: the catalog owns the separator, and the
// pad is done here because there is no `Intl` in the guest.
export const stamp = (second: number): string =>
  tfs("ui.comms.stamp", {
    minutes: `${Math.floor(second / 60)}`.padStart(2, "0"),
    seconds: `${Math.floor(second % 60)}`.padStart(2, "0"),
  });
export const inspectHistory = (count: number): string =>
  tfs("ui.look.history_row", { count });

// The contents block's phase headings and rows: one authored template
// each, never a word joined to a reading (docs/LOCALIZATION.md §5).
export const gasHeading = (reading: string, amount: string): string =>
  tfs("ui.matter.gas", { reading, amount });
export const liquidHeading = (reading: string): string =>
  tfs("ui.matter.liquid", { reading });
export const suspendedHeading = (reading: string): string =>
  tfs("ui.matter.suspended", { reading });
export const solidHeading = (mass: string, reading: string): string =>
  mass
    ? tfs("ui.matter.solid", { mass, reading })
    : tfs("ui.matter.solid_bare", { reading });
export const matterRow = (
  mass: string,
  reading: string,
  amount: string,
): string =>
  mass
    ? tfs("ui.matter.row_weighed", { mass, reading, amount })
    : tfs("ui.matter.row", { reading, amount });

// The HUD's glyphs. A mark is as catalog-owned as a word: a script that
// reads right to left may want another arrow (`ui.chrome.close_mark` is
// the same rule).
export const MARK_DROP = tfs("ui.tray.mark_drop");
export const MARK_THROW = tfs("ui.tray.mark_throw");
export const MARK_STATUS = tfs("ui.tray.mark_status");
export const ITEMS = tfs("ui.tray.items");

// The top-right status cluster: the staff mark and the session holds.
export const STAFF_MARK = tfs("ui.status.staff");
export const STATUS_FROZEN = tfs("ui.status.frozen");
export const STATUS_HELD = tfs("ui.status.held");
export const STATUS_DELAYED = tfs("ui.status.delayed");
// World art still arriving; the loader retries a failure by itself.
export const STATUS_LOADING_WAIT = tfs("ui.status.loading_wait");
export const statusLoading = (done: number, total: number): string =>
  tfs("ui.status.loading", { done, total });
export const statusLoadingFailed = (done: number, total: number): string =>
  tfs("ui.status.loading_failed", { done, total });
export const storageFill = (count: number, cap: number): string =>
  tfs("ui.tray.storage_fill", { count, cap });

// World-hold modal: staff pauses and staged destructive calculations.
export const pauseStaffTitle = (): string => tfs("ui.pause.staff_title");
export const pauseCalculating = (): string => tfs("ui.pause.calculating");
export const pauseStage = (stage: WorldHoldStage): string =>
  stage === "computing"
    ? tfs("ui.pause.stage_computing")
    : stage === "applying"
      ? tfs("ui.pause.stage_applying")
      : tfs("ui.pause.stage_resuming");
export const pausePercent = (percent: number): string =>
  tfs("ui.pause.percent", { percent });
export const pauseQuote = (quote: string): string =>
  tfs("ui.pause.quote", { quote });
export const pauseAttribution = (attribution: string): string =>
  tfs("ui.pause.attribution", { attribution });
