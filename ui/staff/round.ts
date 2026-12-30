import type { ClientLine, ClientReport, Json, UiEvent, UiNode } from "@lunatic/ui";
import { Stack, clientReport } from "@lunatic/ui";
import type { PreparationIssue, RoundStatus } from "../model";
import { entry, press, text } from "../view";
import type { StaffRecordResponse, StaffSession } from "./model";
import { staffRequest } from "./shared/actions";
import * as S from "./strings";

export type RoundControlVerb = "pause" | "resume" | "start_now";

const HOST_ACTION_NOT_SENT = "engine.client.pack.action_not_sent";
const MAX_PAUSE_MESSAGE_BYTES = 256;

function clampPauseMessage(value: string): string {
  let bytes = 0;
  let out = "";
  for (const ch of value) {
    const cp = ch.codePointAt(0) ?? 0;
    const step = cp <= 0x7f ? 1 : cp <= 0x7ff ? 2 : cp <= 0xffff ? 3 : 4;
    if (bytes + step > MAX_PAUSE_MESSAGE_BYTES) break;
    bytes += step;
    out += ch;
  }
  return out;
}

interface RoundPanelState {
  roundId: string;
  roundNumber: number | null;
  phase: RoundStatus["phase"] | null;
  pending: {
    requestId: string;
    action: RoundControlVerb;
    revision: string;
    hostRefusalSeq: number;
  } | null;
  refusalKey: string | null;
  hostRefusalText: string | null;
  lastReplyId: string | null;
  pauseMessage: string;
  pauseMessageRevision: number;
}

const fresh = (roundId = ""): RoundPanelState => ({
  roundId,
  roundNumber: null,
  phase: null,
  pending: null,
  refusalKey: null,
  hostRefusalText: null,
  lastReplyId: null,
  pauseMessage: "",
  pauseMessageRevision: 0,
});

function latestHostActionRefusal(client: ClientReport | null | undefined): ClientLine | null {
  if (!client) return null;
  for (let i = client.lines.length - 1; i >= 0; i--) {
    const line = client.lines[i];
    if (line && line.kind === "refused" && line.key === HOST_ACTION_NOT_SENT) {
      return line;
    }
  }
  return null;
}

let local = fresh();

export function resetRoundPanel(): void {
  local = fresh();
}

function isRoundControlReply(reply: StaffRecordResponse): boolean {
  const query = reply.query;
  return !!query && typeof query === "object" && !Array.isArray(query) && "RoundControl" in query;
}

/** Reconcile pending state and refusal feedback from the latest staff and round views. */
export function observeRoundReply(
  session: StaffSession | null,
  round: RoundStatus | undefined,
  client: ClientReport | null = null,
): void {
  if (!session?.active) {
    local = fresh();
    return;
  }
  if (local.roundId !== session.roundId) local = fresh(session.roundId);
  if (round && (local.roundNumber !== round.round || local.phase !== round.phase)) {
    local.roundNumber = round.round;
    local.phase = round.phase;
    local.refusalKey = null;
    local.hostRefusalText = null;
    if (round.phase !== "playing" && local.pauseMessage) {
      local.pauseMessage = "";
      local.pauseMessageRevision += 1;
    }
  }
  const reply = session.records?.response;
  if (local.pending) {
    if (reply && reply.request_id === local.pending.requestId) {
      local.pending = null;
      local.lastReplyId = reply.request_id;
      local.refusalKey = typeof reply.error === "string" && reply.error ? reply.error : null;
      local.hostRefusalText = null;
    } else if (typeof session.error === "string" && session.error) {
      local.pending = null;
      local.refusalKey = session.error;
      local.hostRefusalText = null;
    } else if (session.revision !== local.pending.revision) {
      local.pending = null;
      local.hostRefusalText = null;
    } else {
      const hostRefusal = latestHostActionRefusal(client);
      if (hostRefusal && hostRefusal.seq > local.pending.hostRefusalSeq) {
        local.pending = null;
        local.refusalKey = null;
        local.hostRefusalText = hostRefusal.text;
      }
    }
    return;
  }
  if (reply && reply.request_id !== local.lastReplyId && isRoundControlReply(reply)) {
    local.lastReplyId = reply.request_id;
    local.refusalKey = typeof reply.error === "string" && reply.error ? reply.error : null;
    local.hostRefusalText = null;
  }
}

export function roundControlDisabled(
  round: RoundStatus | undefined,
  action: RoundControlVerb,
  pending: boolean,
  client: ClientReport | null = null,
): boolean {
  if (!round || pending) return true;
  if (round.phase === "preparing") {
    return (action === "pause" && round.paused)
      || (action === "resume" && !round.paused);
  }
  if (round.phase === "playing") {
    const hold = client?.world_hold ?? null;
    const holdActive = Boolean(hold?.active);
    if (action === "pause") return holdActive;
    if (action === "resume") return !(holdActive && hold?.kind === "staff");
    return true;
  }
  return true;
}

function sendRoundControl(
  session: StaffSession,
  round: RoundStatus | undefined,
  action: RoundControlVerb,
  client: ClientReport | null,
  event?: UiEvent,
): Json | undefined {
  if (!session.active || roundControlDisabled(round, action, !!local.pending, client)) return undefined;
  let payload: Record<string, Json> = { kind: "round_control", action };
  if (action === "pause" && round?.phase === "playing") {
    const raw = typeof event?.value === "string" ? event.value : local.pauseMessage;
    const trimmed = clampPauseMessage(raw.trim());
    if (trimmed) payload = { kind: "round_control", action, message: trimmed };
    local.pauseMessage = "";
    local.pauseMessageRevision += 1;
  } else if (action === "resume" && round?.phase === "playing") {
    local.pauseMessage = "";
    local.pauseMessageRevision += 1;
  }
  const command = staffRequest(session, payload);
  const requestId = (command as { request?: { request_id?: string } }).request?.request_id ?? "";
  const hostRefusalSeq = latestHostActionRefusal(client)?.seq ?? 0;
  local.pending = { requestId, action, revision: session.revision, hostRefusalSeq };
  local.refusalKey = null;
  local.hostRefusalText = null;
  return command;
}

const PHASE_LABELS: Record<RoundStatus["phase"], () => string> = {
  preparing: () => S.ROUND_PHASE_PREPARING,
  playing: () => S.ROUND_PHASE_PLAYING,
  ending: () => S.ROUND_PHASE_ENDING,
};

const ACTION_LABELS: Record<RoundControlVerb, () => string> = {
  pause: () => S.ROUND_ACTION_PAUSE,
  resume: () => S.ROUND_ACTION_RESUME,
  start_now: () => S.ROUND_ACTION_START_NOW,
};

const ISSUE_LABELS: Record<PreparationIssue, () => string> = {
  invalid_draft: () => S.ROUND_ISSUE_INVALID_DRAFT,
  stale: () => S.ROUND_ISSUE_STALE,
  locked: () => S.ROUND_ISSUE_LOCKED,
  allocation_failed: () => S.ROUND_ISSUE_ALLOCATION_FAILED,
  no_assignments: () => S.ROUND_ISSUE_NO_ASSIGNMENTS,
};

const REFUSAL_LABELS: Record<string, () => string> = {
  "staff.stale_round": () => S.ROUND_REFUSED_STALE_ROUND,
  "staff.stale_revision": () => S.ROUND_REFUSED_STALE_REVISION,
  "staff.forbidden": () => S.ROUND_REFUSED_FORBIDDEN,
  "staff.not_authorized": () => S.ROUND_REFUSED_NOT_AUTHORIZED,
  "staff.invalid_request": () => S.ROUND_REFUSED_INVALID_REQUEST,
  "staff.storage_failed": () => S.STORAGE_FAILED,
  "staff.audit_failed": () => S.ROUND_REFUSED_AUDIT_FAILED,
  "staff.intent_pending": () => S.ROUND_REFUSED_INTENT_PENDING,
  "staff.intent_failed": () => S.ROUND_REFUSED_INTENT_FAILED,
  "staff.result_failed": () => S.ROUND_REFUSED_RESULT_FAILED,
  "staff.rejected": () => S.ROUND_REFUSED_REJECTED,
  "staff.round_invalid_phase": () => S.ROUND_REFUSED_INVALID_PHASE,
  "staff.round_no_ready_players": () => S.ROUND_REFUSED_NO_READY_PLAYERS,
  "staff.round_deferred": () => S.ROUND_REFUSED_DEFERRED,
  "staff.round_allocation_failed": () => S.ROUND_REFUSED_ALLOCATION_FAILED,
  "staff.world_hold_active": () => S.ROUND_REFUSED_WORLD_HOLD_ACTIVE,
};

export function knownRoundRefusalText(key: string): string | null {
  const resolve = REFUSAL_LABELS[key];
  return resolve ? resolve() : null;
}

export function roundRefusalText(key: string): string {
  return knownRoundRefusalText(key) ?? S.ROUND_REFUSED_REJECTED;
}

/** Round operator bar: visible only while staff mode is active and round status is disclosed. */
export function roundOperatorBar(
  session: StaffSession,
  round: RoundStatus | undefined,
  client: ClientReport | null = null,
): UiNode | null {
  observeRoundReply(session, round, client);
  if (!session.active || !round) return null;
  const countdown = round.remaining_seconds === null ? "" : ` · ${S.ROUND_COUNTDOWN(round.remaining_seconds)}`;
  const livePaused = round.phase === "playing" && Boolean(client?.world_hold?.active);
  const paused = round.paused || livePaused ? ` · ${S.ROUND_PAUSED}` : "";
  const waiting = round.waiting ? ` · ${S.ROUND_WAITING}` : "";
  const statusLine = `${S.ROUND_STATUS(round.round, PHASE_LABELS[round.phase]())}${countdown}${paused}${waiting}`;
  const fault = round.fault ? ` · ${ISSUE_LABELS[round.fault]()}` : "";
  const cohortLine = `${S.ROUND_COHORT(round.ready, round.connected)}${fault}`;
  const feedback = local.pending
    ? S.ROUND_PENDING(ACTION_LABELS[local.pending.action]())
    : local.refusalKey
    ? roundRefusalText(local.refusalKey)
    : local.hostRefusalText;
  const pending = !!local.pending;
  const playing = round.phase === "playing";
  const pauseDisabled = roundControlDisabled(round, "pause", pending, client);
  const actions: RoundControlVerb[] = ["pause", "resume", "start_now"];
  const controlNodes: UiNode[] = [
    ...(playing ? [
      text("staff/round/pause-message/label", S.ROUND_PAUSE_MESSAGE_LABEL, ["staff-muted"]),
      entry(
        "staff/round/pause-message",
        local.pauseMessage,
        (value) => {
          local.pauseMessage = clampPauseMessage(value);
          return undefined;
        },
        {
          label: S.ROUND_PAUSE_MESSAGE_LABEL,
          cls: ["staff-round-pause-message"],
          disabled: pauseDisabled,
          revision: local.pauseMessageRevision,
          debounceMs: 120,
        },
      ),
    ] : []),
    ...actions.map((action) =>
      press(
        `staff/round/${action}`,
        ACTION_LABELS[action](),
        (e, rawView) => sendRoundControl(
          session,
          round,
          action,
          rawView ? clientReport(rawView) : client,
          e,
        ),
        {
          variant: action === "start_now" ? "primary" : "ghost",
          disabled: roundControlDisabled(round, action, pending, client),
          ...(playing && action === "pause" ? { submit: "staff/round/pause-message" } : {}),
        },
      ),
    ),
  ];
  return Stack("staff/round", [
    Stack("staff/round/summary", [
      text("staff/round/status", statusLine, ["staff-mono"]),
      text("staff/round/cohort", cohortLine, ["staff-muted"]),
      feedback ? text("staff/round/feedback", feedback, [local.pending ? "staff-muted" : "staff-warning"]) : null,
    ].filter(Boolean) as UiNode[], { cls: ["staff-round-summary"], gap: 8, align: "center" }),
    Stack("staff/round/controls", controlNodes, { cls: ["staff-round-controls"], gap: 6, align: "center" }),
  ], { cls: ["staff-round-bar"], gap: 12, align: "center" });
}
