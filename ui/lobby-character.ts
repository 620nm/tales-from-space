// Character setup and out-of-character communication during round
// preparation. The server draft wins; this package's device record only
// fills an untouched draft (revision 0) after a server or game restart.
import type { Json, UiNode } from "@lunatic/ui";
import { clientReport, packageRecord, packageRecordWrite } from "@lunatic/ui";
import type { PanelDocument } from "./document-model";
import type {
  CharacterDraft,
  GameplayView,
  PreparationDraftLimits,
  PreparationIssue,
  PreparationState,
  RoundStatus,
} from "./model";
import { column, entry, panel, press, row, screen, select, some, text, type Command } from "./view";
import { chatPanel } from "./chat";
import { contactPanel } from "./contact/actions";
import { crewScreenOf, type CrewScreen } from "./lobby";
import * as S from "./strings";

type LobbyView = GameplayView;

const FALLBACK_ROLE = "assistant";
const EMPTY_DRAFT: CharacterDraft = { name: "", choices: {} };

/** Fallback bounds mirroring engine `PreparationDraftLimits::DEFAULT` for
 *  fixtures that omit `state.preparation.limits` (checked by `tools/test-lobby-character.mjs`). */
export const DEFAULT_DRAFT_LIMITS: PreparationDraftLimits = {
  name_max_scalars: 64,
  name_max_bytes: 256,
  choices_max_bytes: 4096,
  choices_max_depth: 8,
  choices_max_object_keys: 64,
  choices_max_array_len: 64,
  choices_max_key_bytes: 64,
  choices_max_string_bytes: 256,
};

function positiveLimit(value: unknown, fallback: number): number {
  return typeof value === "number" && Number.isInteger(value) && value > 0 ? value : fallback;
}

export function draftLimitsOf(prep: PreparationState | undefined): PreparationDraftLimits {
  const raw = prep?.limits;
  if (!raw || typeof raw !== "object") return DEFAULT_DRAFT_LIMITS;
  return {
    name_max_scalars: positiveLimit(raw.name_max_scalars, DEFAULT_DRAFT_LIMITS.name_max_scalars),
    name_max_bytes: positiveLimit(raw.name_max_bytes, DEFAULT_DRAFT_LIMITS.name_max_bytes),
    choices_max_bytes: positiveLimit(raw.choices_max_bytes, DEFAULT_DRAFT_LIMITS.choices_max_bytes),
    choices_max_depth: positiveLimit(raw.choices_max_depth, DEFAULT_DRAFT_LIMITS.choices_max_depth),
    choices_max_object_keys: positiveLimit(raw.choices_max_object_keys, DEFAULT_DRAFT_LIMITS.choices_max_object_keys),
    choices_max_array_len: positiveLimit(raw.choices_max_array_len, DEFAULT_DRAFT_LIMITS.choices_max_array_len),
    choices_max_key_bytes: positiveLimit(raw.choices_max_key_bytes, DEFAULT_DRAFT_LIMITS.choices_max_key_bytes),
    choices_max_string_bytes: positiveLimit(raw.choices_max_string_bytes, DEFAULT_DRAFT_LIMITS.choices_max_string_bytes),
  };
}

interface RoleChoices {
  name: string;
  ranked: string[];
  fallback: boolean;
}

interface LocalPreparationDraft {
  round: number;
  revision: number;
  authoritative: string;
  draft: CharacterDraft;
}

let localPreparationDraft: LocalPreparationDraft | null = null;

const ISSUE_LABELS: Record<PreparationIssue, string> = {
  invalid_draft: S.tfs("ui.lobby.issue.invalid_draft"),
  stale: S.tfs("ui.lobby.issue.stale"),
  locked: S.tfs("ui.lobby.issue.locked"),
  allocation_failed: S.tfs("ui.lobby.issue.allocation_failed"),
  no_assignments: S.tfs("ui.lobby.issue.no_assignments"),
};

function roundOf(view: LobbyView): RoundStatus | undefined {
  return view.state.round;
}

function preparationOf(view: LobbyView): PreparationState | undefined {
  return view.state.preparation;
}

function preparationPending(view: LobbyView): boolean {
  return view.state.preparationPending === true;
}

function starting(view: LobbyView): boolean {
  const round = roundOf(view);
  return round?.phase === "preparing"
    && round.remaining_seconds === 0
    && round.ready > 0
    && !round.paused
    && !round.fault;
}

function followOnLocked(view: LobbyView): boolean {
  return (preparationPending(view) && !view.state.preparationCanQueue) || starting(view);
}

function isPlainObject(value: unknown): value is Record<string, Json> {
  return !!value && typeof value === "object" && !Array.isArray(value);
}

function rankedOf(draft: CharacterDraft): string[] {
  const raw = draft.choices?.ranked;
  return Array.isArray(raw)
    ? raw.filter((job): job is string => typeof job === "string")
    : [];
}

function fallbackOf(draft: CharacterDraft): boolean {
  return draft.choices?.fallback === true;
}

function withChoices(name: string, ranked: string[], fallback: boolean): CharacterDraft {
  return { name, choices: { fallback, ranked } };
}

function draftOf(view: LobbyView): CharacterDraft {
  const draft = preparationOf(view)?.draft;
  if (!draft) return EMPTY_DRAFT;
  return {
    name: draft.name ?? "",
    choices: isPlainObject(draft.choices) ? draft.choices : {},
  };
}

function localDraftChoicesFit(view: LobbyView, draft: CharacterDraft, crew = crewScreenOf(view)): boolean {
  const prep = preparationOf(view);
  if (!prep || !crew) return false;
  const limits = draftLimitsOf(prep);
  const known = new Set(crew.roles.map((role) => role.id));
  const ranked = rankedOf(draft);
  const fallback = fallbackOf(draft);
  if (
    ranked.length > limits.choices_max_array_len
    || new Set(ranked).size !== ranked.length
    || ranked.some((role) => !known.has(role) || utf8Bytes(role) > limits.choices_max_string_bytes)
    || (fallback && !known.has(crew.fallback ?? FALLBACK_ROLE))
    || limits.choices_max_object_keys < 2
    || limits.choices_max_depth < 2
    || limits.choices_max_key_bytes < "fallback".length
    || utf8Bytes(JSON.stringify({ fallback, ranked })) > limits.choices_max_bytes
  ) return false;
  const name = serverTrim(draft.name);
  return !name || draftNameFits(name, limits);
}

function localDraftEditable(view: LobbyView): boolean {
  const prep = preparationOf(view);
  return !!prep?.can_edit
    && !prep.ready
    && !followOnLocked(view)
    && !serverTrim(draftOf(view).name);
}

/** Drops local selections when their authoritative preparation or roster changes. */
function currentLocalDraft(view: LobbyView, crew?: CrewScreen | null): CharacterDraft | null {
  const prep = preparationOf(view);
  if (!localPreparationDraft) return null;
  if (!prep || !localDraftEditable(view)) {
    localPreparationDraft = null;
    return null;
  }
  const staged = localPreparationDraft;
  if (
    staged.round !== prep.round
    || staged.revision !== prep.revision
    || staged.authoritative !== JSON.stringify(draftOf(view))
    || !localDraftChoicesFit(view, staged.draft, crew)
  ) localPreparationDraft = null;
  return localPreparationDraft?.draft ?? null;
}

function preparationCommand(
  view: LobbyView,
  draft: CharacterDraft,
): Command | undefined {
  const prep = preparationOf(view);
  const round = roundOf(view);
  if (!prep) return undefined;
  return {
    kind: "character_draft",
    round: prep.round ?? round?.round ?? 0,
    revision: prep.revision,
    draft,
  };
}

/** A queued choice needs a name. The draft being restored is not in this view yet. */
function awaitingDraft(view: LobbyView, visible: CharacterDraft): boolean {
  if (serverTrim(visible.name)) return false;
  const prep = preparationOf(view);
  return preparationPending(view)
    || (restoreAwaiting && prep?.revision === 0 && prep.round === restoreRound && !prep.issue);
}

function changeDraft(
  view: LobbyView,
  change: (draft: CharacterDraft) => CharacterDraft,
): Command | undefined {
  const prep = preparationOf(view);
  if (!prep || !prep.can_edit || prep.ready || followOnLocked(view)) return undefined;
  const base = draftOf(view);
  const current = currentLocalDraft(view) ?? base;
  const next = change(current);
  if (awaitingDraft(view, current) && (preparationPending(view) || !serverTrim(next.name))) return undefined;
  if (serverTrim(base.name)) return preparationCommand(view, next);

  // The host may dispatch the click after blur on this very same view.
  // Retain the name as well as the choices until the authority advances.
  const named = !!serverTrim(next.name);
  if (localDraftChoicesFit(view, next)) {
    const same = !named && fallbackOf(next) === fallbackOf(base)
      && JSON.stringify(rankedOf(next)) === JSON.stringify(rankedOf(base));
    localPreparationDraft = same ? null : {
      round: prep.round, revision: prep.revision, authoritative: JSON.stringify(base), draft: next,
    };
  }
  return named ? preparationCommand(view, next) : undefined;
}

/** The disclosed preparation issue's words, for whichever lobby
 *  surface the session is looking at when the server states one.
 *  Locked has two faces: a ready player locked their own draft, or
 *  setup closed around a player who never readied. Say which. */
export function preparationIssueLabel(view: GameplayView): string | null {
  const lobby = view as LobbyView;
  const issue = preparationOf(lobby)?.issue ?? roundOf(lobby)?.fault;
  if (!issue) return null;
  return issue === "locked" && !preparationOf(lobby)?.ready
    ? S.tfs("ui.lobby.issue.locked_closed")
    : ISSUE_LABELS[issue];
}

function issueNotice(view: LobbyView): UiNode | null {
  const label = preparationIssueLabel(view);
  if (!label) return null;
  return text("preparation/issue", label, ["lobby-notice"]);
}

type EditChoices = (edit: (current: RoleChoices) => CharacterDraft) => Command | undefined;

function rankRows(
  editChoices: EditChoices,
  rankedList: string[],
  names: ReadonlyMap<string, string>,
  disabled: boolean,
): UiNode[] {
  function edit(index: number, step: -1 | 0 | 1): Command | undefined {
    return editChoices((current) => {
      const next = current.ranked;
      const to = index + step;
      if (step === 0) next.splice(index, 1);
      else if (to >= 0 && to < next.length) [next[index], next[to]] = [next[to], next[index]];
      return withChoices(current.name, next, current.fallback);
    });
  }
  return rankedList.map((job, index) => {
    const id = `preparation/ranked/${job}`;
    const label = names.get(job) ?? job;
    return row(id, [
      text(`${id}/number`, `${index + 1}`, ["lobby-rank-number"]),
      text(`${id}/name`, label, ["lobby-rank-name"]),
      row(`${id}/controls`, [
        press(`${id}/up`, S.tfs("ui.tray.mark_throw"), () => edit(index, -1), { label: S.tfs("ui.lobby.rank_up"), disabled: disabled || index === 0, cls: ["lobby-rank-button"] }),
        press(`${id}/down`, S.tfs("ui.tray.mark_drop"), () => edit(index, 1), { label: S.tfs("ui.lobby.rank_down"), disabled: disabled || index + 1 >= rankedList.length, cls: ["lobby-rank-button"] }),
        press(`${id}/remove`, S.CLOSE_MARK, () => edit(index, 0), { label: S.tfs("ui.lobby.rank_remove"), disabled, cls: ["lobby-rank-button"] }),
      ], { cls: ["lobby-rank-controls"] }),
    ], { cls: ["lobby-rank-row"] });
  });
}

function characterEditor(view: LobbyView, crew: CrewScreen | null, local: CharacterDraft | null): UiNode {
  const prep = preparationOf(view);
  const draft = draftOf(view);
  const visible = local ?? draft;
  const open = !!prep?.can_edit && !prep.ready && !starting(view);
  const editable = open && !awaitingDraft(view, visible);
  const locked = !editable || followOnLocked(view);
  const offered = new Map<string, string>();
  for (const role of crew?.roles ?? []) offered.set(role.id, role.name);
  const fallback = crew?.fallback ?? FALLBACK_ROLE;
  const fallbackName = offered.get(fallback);
  // A saved or previously accepted draft may name jobs absent on this map.
  // Render and edit the same filtered list so row positions stay aligned.
  function choicesFor(current: CharacterDraft): RoleChoices {
    return {
      name: current.name,
      ranked: [...new Set(rankedOf(current).filter((job) => offered.has(job)))],
      fallback: fallbackName !== undefined && fallbackOf(current),
    };
  }
  const editChoices: EditChoices = (edit) => changeDraft(view, (current) => edit(choicesFor(current)));
  const { ranked: rankedList, fallback: fallbackChosen } = choicesFor(visible);
  const ranked = new Set(rankedList);
  const addChoices = [{ value: "", text: S.tfs("ui.lobby.rank_add") }];
  for (const [value, text] of offered) {
    if (!ranked.has(value)) addChoices.push({ value, text });
  }
  const fallbackValue = fallbackChosen ? fallback : "__lobby__";
  const fallbackChoices = [{ value: "__lobby__", text: S.tfs("ui.lobby.fallback_lobby") }];
  if (fallbackName !== undefined) {
    fallbackChoices.push({ value: fallback, text: S.tfs("ui.lobby.fallback_job", { job: fallbackName }) });
  }
  return column("preparation/editor", some(
    text("preparation/editor/title", S.tfs("ui.lobby.preparation.character"), ["lobby-section-title"]),
    text("preparation/editor/hint", S.tfs("ui.lobby.preparation.hint"), ["hint"]),
    row("preparation/name-row", [
      text("preparation/name-label", S.tfs("ui.lobby.preparation.name"), ["lobby-field-label"]),
      entry("preparation/name", visible.name, (value) => value === visible.name
        ? undefined
        : editChoices((current) => withChoices(value, current.ranked, current.fallback)), {
        label: S.tfs("ui.lobby.preparation.name"),
        disabled: !open || preparationPending(view),
        cls: ["lobby-name-entry"],
      }),
    ], { cls: ["lobby-field"] }),
    open && !serverTrim(draft.name)
      ? text("preparation/name-empty", local && !serverTrim(local.name)
        ? S.tfs("ui.lobby.preparation.unsaved_roles")
        : S.tfs("ui.lobby.preparation.name_empty"), ["hint"])
      : null,
    text("preparation/ranked-title", S.tfs("ui.lobby.preparation.ranked"), ["lobby-section-title"]),
    column("preparation/ranked", rankRows(editChoices, rankedList, offered, locked), { cls: ["lobby-ranked"] }),
    rankedList.length ? null : text("preparation/ranked-empty", offered.size
      ? S.tfs("ui.lobby.preparation.ranked_empty")
      : crew ? S.tfs("ui.crew.empty") : S.tfs("ui.crew.waiting"), ["hint"]),
    row("preparation/add-row", [
      text("preparation/add-label", S.tfs("ui.lobby.rank_add"), ["lobby-field-label"]),
      select("preparation/add", "", addChoices, (value) => {
        if (!offered.has(value) || ranked.has(value)) return undefined;
        return editChoices((current) => withChoices(current.name, [...current.ranked, value], current.fallback));
      }, { label: S.tfs("ui.lobby.rank_add"), disabled: locked || addChoices.length === 1, cls: ["lobby-add-select"] }),
    ], { cls: ["lobby-field"] }),
    text("preparation/fallback-title", S.tfs("ui.lobby.preparation.fallback"), ["lobby-section-title"]),
    row("preparation/fallback-row", [
      select("preparation/fallback", fallbackValue, fallbackChoices, (value) => {
        if (fallbackName === undefined || (value !== "__lobby__" && value !== fallback)) return undefined;
        return editChoices((current) => withChoices(current.name, current.ranked, value === fallback));
      }, { label: S.tfs("ui.lobby.preparation.fallback"), disabled: locked || !fallbackName, cls: ["lobby-fallback-select"] }),
    ], { cls: ["lobby-field"] }),
    issueNotice(view),
    preparationPending(view)
      ? text("preparation/pending", S.tfs("ui.lobby.preparation.updating"), ["lobby-pending"])
      : null,
    storageFailed(view)
      ? text("preparation/storage-unavailable", S.tfs("ui.lobby.preparation.saving_unavailable"), ["lobby-notice"])
      : null,
    savedUnusable(view, crew)
      ? text("preparation/saved-unusable", S.tfs("ui.lobby.preparation.saved_unusable"), ["lobby-notice"])
      : null,
  ), { cls: ["lobby-editor"] });
}

/** Restores the server saw (a pending view followed the send), and sends
 *  of any kind per round or per written value. A send dropped under a
 *  trusted modal or a newer view leaves no trace and is resent on a later
 *  view; one send per view at most, and no send queues a view of its own. */
const SEEN_TRIES = 3;
const SEND_CAP = 64;
const ACTION_RESUMED_KEY = "engine.client.pack.actions_resumed";
const ACTION_NOT_SENT_KEY = "engine.client.pack.action_not_sent";
let restoreRound: number | null = null;
let restoreSeen = 0;
let restoreSends = 0;
let restoreAwaiting = false;
let restoreOffer: RoleChoices | null = null;
let lastWritten = "";
let writeSends = 0;
let lastDeliveryResumeSeq = 0;
let lastRecordState = "";

/** Resets local draft-sync retry state (used by unit tests). */
export function resetDraftSync(): void {
  localPreparationDraft = null;
  restoreRound = null;
  restoreSeen = 0;
  restoreSends = 0;
  restoreAwaiting = false;
  restoreOffer = null;
  lastWritten = "";
  writeSends = 0;
  lastDeliveryResumeSeq = 0;
  lastRecordState = "";
}

function latestDeliveryResumeSeq(view: LobbyView): number {
  const report = clientReport(view as unknown as Json);
  if (!report) return 0;
  for (let i = report.lines.length - 1; i >= 0; i--) {
    const line = report.lines[i];
    if (line && (line.key === ACTION_RESUMED_KEY || line.key === ACTION_NOT_SENT_KEY)) {
      return line.seq;
    }
  }
  return 0;
}

/** Storage really failed (package-record.md fault list); an `invalid`
 *  fault is a dropped or refused write that a later view resends. */
function storageFailed(view: LobbyView): boolean {
  const fault = packageRecord(view)?.fault;
  return fault === "write" || fault === "read" || fault === "scope";
}

function normalDraft(recordValue: unknown): RoleChoices | null {
  if (!recordValue || typeof recordValue !== "object" || Array.isArray(recordValue)) return null;
  const raw = (recordValue as { draft?: unknown }).draft;
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return null;
  const draft = raw as Record<string, unknown>;
  const name = typeof draft.name === "string" ? draft.name : "";
  if (draft.choices && typeof draft.choices === "object" && !Array.isArray(draft.choices)) {
    const choices = draft.choices as Record<string, unknown>;
    const ranked = Array.isArray(choices.ranked)
      ? choices.ranked.filter((job): job is string => typeof job === "string")
      : [];
    return { name, ranked, fallback: choices.fallback === true };
  }
  const ranked = Array.isArray(draft.ranked_jobs)
    ? draft.ranked_jobs.filter((job): job is string => typeof job === "string")
    : [];
  return { name, ranked, fallback: draft.fallback === true };
}

const emptyChoices = (draft: RoleChoices): boolean =>
  !draft.name && !draft.ranked.length && !draft.fallback;

const emptyDraft = (draft: CharacterDraft): boolean =>
  !draft.name && !rankedOf(draft).length && !fallbackOf(draft);

function roleChoices(draft: CharacterDraft): RoleChoices {
  return { name: draft.name, ranked: rankedOf(draft), fallback: fallbackOf(draft) };
}

function sameChoices(left: RoleChoices | null, right: RoleChoices): boolean {
  return left !== null && left.name === right.name && left.fallback === right.fallback
    && left.ranked.length === right.ranked.length
    && left.ranked.every((job, index) => job === right.ranked[index]);
}

/** The server's trim (Rust `str::trim`), not JavaScript's: the two
 *  differ at U+FEFF, which JS strips and the server keeps, and at
 *  U+0085, which the server strips and JS keeps. Trimming our way
 *  would silently change a name the server accepts, or refuse one
 *  it would accept trimmed. */
function serverSpace(cp: number): boolean {
  return (
    (cp >= 0x09 && cp <= 0x0d) ||
    cp === 0x20 ||
    cp === 0x85 ||
    cp === 0xa0 ||
    cp === 0x1680 ||
    (cp >= 0x2000 && cp <= 0x200a) ||
    cp === 0x2028 ||
    cp === 0x2029 ||
    cp === 0x202f ||
    cp === 0x205f ||
    cp === 0x3000
  );
}
export function serverTrim(name: string): string {
  const chars = [...name];
  let lo = 0;
  let hi = chars.length;
  while (lo < hi && serverSpace(chars[lo]!.codePointAt(0)!)) lo++;
  while (hi > lo && serverSpace(chars[hi - 1]!.codePointAt(0)!)) hi--;
  return chars.slice(lo, hi).join("");
}

function utf8Bytes(text: string): number {
  let bytes = 0;
  for (const ch of text) {
    const cp = ch.codePointAt(0)!;
    bytes += cp < 0x80 ? 1 : cp < 0x800 ? 2 : cp < 0x10000 ? 3 : 4;
  }
  return bytes;
}

/** The server's name rule, mirrored so a restore it would refuse is
 *  never sent: bounded by the disclosed `PreparationDraftLimits` with no
 *  control characters (engine `crates/lunatic-content/src/gamemode/preparation_validation.rs`
 *  & `crates/lunatic-network/src/draft_choices.rs`). */
export function draftNameFits(
  name: string,
  limits: PreparationDraftLimits = DEFAULT_DRAFT_LIMITS,
): boolean {
  let scalars = 0;
  let bytes = 0;
  for (const ch of name) {
    const cp = ch.codePointAt(0)!;
    if (cp < 0x20 || (cp >= 0x7f && cp <= 0x9f)) return false;
    scalars++;
    bytes += cp < 0x80 ? 1 : cp < 0x800 ? 2 : cp < 0x10000 ? 3 : 4;
  }
  return scalars > 0 && scalars <= limits.name_max_scalars && bytes <= limits.name_max_bytes;
}

/** The stored draft as the server would accept it, or null when no
 *  faithful send exists: unknown jobs drop and duplicates collapse,
 *  but a name or ranking that no longer fits is the player's to redo. */
function restorableDraft(view: LobbyView, crew: CrewScreen | null): CharacterDraft | null {
  const prep = preparationOf(view);
  const stored = normalDraft(packageRecord(view)?.value);
  if (!prep || !stored || !crew) return null;
  const limits = draftLimitsOf(prep);
  const name = serverTrim(stored.name);
  if (!draftNameFits(name, limits)) return null;
  const known = new Set(crew.roles.map((role) => role.id));
  const ranked = [...new Set(stored.ranked.filter((job) => known.has(job)))];
  if (ranked.length > limits.choices_max_array_len) return null;
  if (ranked.some((job) => utf8Bytes(job) > limits.choices_max_string_bytes)) return null;
  const candidate = withChoices(name, ranked, stored.fallback && known.has(crew.fallback));
  if (utf8Bytes(JSON.stringify(candidate.choices)) > limits.choices_max_bytes) return null;
  return candidate;
}

/** A saved setup sits in the device record but no send of it would be
 *  accepted; say so instead of letting a refusal blame the player. */
function savedUnusable(view: LobbyView, crew: CrewScreen | null): boolean {
  const prep = preparationOf(view);
  const stored = normalDraft(packageRecord(view)?.value);
  if (!prep || prep.revision > 0 || !stored || emptyChoices(stored)) return false;
  if (!emptyDraft(draftOf(view)) || !prep.can_edit || prep.ready || prep.issue) return false;
  if (!crew) return false;
  return restorableDraft(view, crew) === null;
}

/** Keeps the accepted server draft (name, ranked roles, fallback only) in
 *  this package's device record, and offers it back while the server
 *  holds an untouched one; none after the server states an issue. */
export function draftOnView(
  view: GameplayView,
  panelDocuments?: readonly PanelDocument[],
): Command | undefined {
  const localCrew = localPreparationDraft && localDraftEditable(view)
    ? crewScreenOf(view, panelDocuments) : undefined;
  const local = currentLocalDraft(view, localCrew);
  const prep = preparationOf(view);
  const record = packageRecord(view);
  if (!prep || !record) {
    restoreAwaiting = false;
    return undefined;
  }
  const resumeSeq = latestDeliveryResumeSeq(view);
  if (resumeSeq > lastDeliveryResumeSeq) {
    lastDeliveryResumeSeq = resumeSeq;
    restoreSends = 0;
    writeSends = 0;
  }
  const recordState = JSON.stringify([record.persistent, record.fault, record.value]);
  if (recordState !== lastRecordState) {
    lastRecordState = recordState;
    writeSends = 0;
  }
  const stored = normalDraft(record.value);
  const current = draftOf(view);
  if (prep.revision > 0) {
    const accepted = roleChoices(current);
    // Revision one can acknowledge a restore filtered for this map. Keep
    // the original preferences until the player submits a different draft.
    const saved = stored && prep.round === restoreRound && prep.revision === 1 && sameChoices(restoreOffer, accepted)
      ? { ...stored, name: accepted.name }
      : accepted;
    if ((record.value as { version?: unknown } | null)?.version === 2 && sameChoices(stored, saved)) return undefined;
    const value = {
      version: 2,
      draft: withChoices(saved.name, saved.ranked, saved.fallback),
    };
    const encoded = JSON.stringify(value);
    if (encoded !== lastWritten) { lastWritten = encoded; writeSends = 0; }
    if (writeSends >= SEND_CAP) return undefined;
    writeSends++;
    return packageRecordWrite(value);
  }
  if (prep.round !== restoreRound) {
    restoreRound = prep.round; restoreSeen = 0; restoreSends = 0; restoreAwaiting = false;
    restoreOffer = null;
  }
  if (restoreAwaiting && preparationPending(view)) restoreSeen++;
  restoreAwaiting = false;
  if (local || !stored || emptyChoices(stored) || !emptyDraft(current) || !prep.can_edit || prep.ready
    || prep.issue || preparationPending(view)) return undefined;
  const crew = localCrew === undefined ? crewScreenOf(view, panelDocuments) : localCrew;
  if (!crew || restoreSeen >= SEEN_TRIES || restoreSends >= SEND_CAP) return undefined;
  const candidate = restorableDraft(view, crew);
  if (!candidate) return undefined;
  restoreSends++;
  restoreAwaiting = true;
  restoreOffer = roleChoices(candidate);
  return preparationCommand(view, candidate);
}

/** The chat owner supplies the OOC filter and persistent `chat` composer. */
function oocPanel(view: LobbyView): UiNode {
  const panels = chatPanel(view, { mode: "ooc", layout: "lobby" });
  const chat = panels[0];
  if (chat) return {
    ...chat,
    class: chat.class?.includes("lobby-ooc-screen")
      ? chat.class
      : [...(chat.class ?? []), "lobby-ooc-screen"],
    style: { ...(chat.style ?? {}), height: "100%", maxHeight: "100%", minHeight: 0 },
  };
  return panel("lobby-ooc", [text("lobby/ooc/empty", S.tfs("ui.comms.empty"), ["hint"])], {
    cls: ["pane", "lobby-ooc-screen"],
  });
}

function footer(view: LobbyView, local: CharacterDraft | null): UiNode[] {
  const round = roundOf(view);
  const prep = preparationOf(view);
  if (!round) return [];
  const phase = round.phase === "preparing"
    ? S.tfs("ui.lobby.phase.preparing")
    : round.phase === "playing"
      ? S.tfs("ui.lobby.phase.playing")
      : S.tfs("ui.lobby.phase.ending");
  // A held countdown still names its full length, so `waiting` (no
  // ready player yet) must outrank the seconds it is not spending.
  const timer = starting(view)
    ? S.tfs("ui.lobby.starting")
    : round.waiting
    ? S.tfs("ui.lobby.waiting")
    : round.remaining_seconds === null
    ? S.tfs("ui.lobby.countdown_waiting")
    : S.tfs("ui.lobby.countdown", { seconds: round.remaining_seconds });
  return [
    row("lobby/status-footer", [
      text("lobby/status-footer/phase", phase, ["lobby-phase"]),
      text("lobby/status-footer/timer", timer, ["lobby-timer"]),
      ...(round.paused
        ? [text("lobby/status-footer/paused", S.tfs("ui.lobby.paused"), ["lobby-paused"])]
        : []),
    ], { cls: ["lobby-status-footer"] }),
    row("lobby/readiness-footer", [
      text("lobby/readiness-footer/ready", S.tfs("ui.lobby.ready_count", { ready: round.ready }), ["lobby-ready-count"]),
      text("lobby/readiness-footer/connected", S.tfs("ui.lobby.connected_count", { connected: round.connected }), ["lobby-connected-count"]),
      prep?.ready
        ? press("preparation/ready", S.tfs("ui.lobby.unready"), {
            kind: "ready", round: prep.round, revision: prep.revision, ready: false,
        }, { variant: "selected", disabled: !prep.can_ready || followOnLocked(view), cls: ["lobby-ready-button"] })
        : press("preparation/ready", S.tfs("ui.lobby.ready"), {
            kind: "ready", round: prep?.round ?? round.round, revision: prep?.revision ?? 0, ready: true,
          }, { variant: "primary", disabled: !prep?.can_ready || !serverTrim((local ?? draftOf(view)).name) || followOnLocked(view), cls: ["lobby-ready-button"] }),
    ], { cls: ["lobby-readiness-footer"] }),
  ];
}

/** The bounded preparation shell: OOC and contact share the left column. */
export function preparationPanels(
  view: GameplayView,
  panelDocuments?: readonly PanelDocument[],
): UiNode[] {
  const lobby = view as LobbyView;
  const crew = crewScreenOf(lobby, panelDocuments);
  const local = currentLocalDraft(lobby, crew);
  const contact = contactPanel(lobby);
  return [panel("lobby-preparation", [
    column("lobby-ooc-column", [
      oocPanel(lobby),
      ...some(contact
        ? panel("preparation-contact", [contact], { cls: ["hudgroup", "lobby-contact"] })
        : null),
    ], { cls: ["lobby-ooc-column"] }),
    screen("lobby-setup", {
      toolbar: [
        text("lobby/setup/title", S.tfs("ui.lobby.preparation.title"), ["titlebar-title"]),
        text("lobby/setup/round", S.tfs("ui.lobby.round", { round: roundOf(lobby)?.round ?? preparationOf(lobby)?.round ?? 0 }), ["lobby-round"]),
      ],
      body: [characterEditor(lobby, crew, local)],
      footer: footer(lobby, local),
    }, { cls: ["pane", "lobby-setup-screen"] }),
  ], { cls: ["pane", "lobby-shell"] })];
}
