import { Card, Field, Stack, clientReport, type ClientReport, type Json, type UiNode } from "@lunatic/ui";
import type { GameplayView } from "../../model";
import { tfs } from "../../strings";
import { entry, press, text, type Command } from "../../view";
import { caseFlowPending, createCaseRequest, openCaseRequest, openedCaseRef } from "../flows";
import {
  accountRef, isDecimalId, readStaff, refKey, shortProfileId,
  type ParticipantCaseEntry, type ParticipantControl, type StaffCase, type StaffRef, type StaffSession,
} from "../model";
import { participantError } from "../notice";
import { canonical } from "../profile/read-intents";
import { freezeReference, localButton, staffRequest } from "../shared/actions";
import { hostFailure, staffReadBusy } from "../shared/requests";
import * as S from "../strings";
import { choiceKey, targetPicker, targets, type Target } from "./participant-targets";
import { cachedCase, casePageFor, casePageLimit, objectValue, queryJson } from "./records";

const root = "staff/cases/participant";
const words = (key: string, args?: Record<string, string | number>) => tfs(`ui.staff.participant.${key}`, args);
const MS_PER_MINUTE = 60_000;
const HISTORY_PAGE = 8;

interface Review {
  reference: StaffRef;
  target: Target;
  round: string;
  revision: string;
  decision: ParticipantControl;
}

const freshDraft = (identity = "") => ({ identity, choice: "", filter: "", reason: "", minutes: "60" });
let scope = "";
let draft = freshDraft();
let review: Review | null = null;
let pending: { review: Review; id: string; hostSeq: number } | null = null;
let feedback: { reference: StaffRef; message: string; success: boolean } | null = null;
let held = false;
let historyOffset = { identity: "", start: 0 };

function operatorScope(session: StaffSession | null): string {
  return session?.allowed && session.active && session.participantControl === true && session.operator
    ? `${session.roundId}/${session.operator.id}` : "";
}

function authorized(session: StaffSession | null): session is StaffSession {
  const next = operatorScope(session);
  if (next !== scope) {
    scope = next;
    draft = freshDraft();
    review = pending = feedback = null;
    historyOffset = { identity: "", start: 0 };
  }
  return !!scope;
}

export function participantBusy(): boolean {
  return pending !== null;
}

/** The native receipt serializes an omitted optional duration as null. */
function matchesDecision(query: unknown, { reference, target, decision }: Review): boolean {
  const participant = { case: reference, profile: target.profile, action: decision };
  if (canonical(query) === canonical({ Participant: participant })) return true;
  return decision !== "Lift" && "Refuse" in decision && decision.Refuse.duration_ms === undefined
    && canonical(query) === canonical({ Participant: {
      ...participant, action: { Refuse: { ...decision.Refuse, duration_ms: null } },
    } });
}

/** A read can recover a lost receipt. It never repeats the mutation. */
function refresh(session: StaffSession, reference: StaffRef, message: string, success = false): Command {
  pending = null;
  feedback = { reference, message, success };
  return staffRequest(session, {
    kind: "query",
    query: queryJson("case", { case: reference, limit: casePageLimit(session, reference) }),
  }) as Command;
}

export function participantViewAction(session: StaffSession | null, client: ClientReport | null = null): Json | undefined {
  held = !!client?.world_hold?.active;
  // An error may replace the entire payload. Retire the decision first and
  // recover the roster only for the same active operator and round.
  if (pending && session?.error && session.active && session.allowed && session.operator
      && session.participant_control === undefined && scope === `${session.roundId}/${session.operator.id}`) {
    const reference = pending.review.reference;
    authorized(session);
    return refresh(session, reference, words("unknown"));
  }
  if (!authorized(session) || !pending) return undefined;
  const { reference, target, round } = pending.review;
  const response = session.records?.response;
  if (response?.request_id === pending.id && matchesDecision(response.query, pending.review)) {
    if (response.error) return refresh(session, reference, participantError(response.error));
    const result = objectValue(response.result);
    const event = objectValue(result?.event);
    if (result?.kind === "participant" && result.profile === target.profile && canonical(result.case) === canonical(reference)
        && event?.kind === "event" && event.round === round && isDecimalId(event.id)) {
      draft = freshDraft();
      return refresh(session, reference, words("confirmed", { profile: shortProfileId(target.profile), round, event: event.id }), true);
    }
    return refresh(session, reference, words("unknown"));
  }
  // A pre-intent refusal replaces the payload, without an attributable reply.
  if (session.error || hostFailure(client) > pending.hostSeq) return refresh(session, reference, words("unknown"));
  return undefined;
}

function validReason(reason: string): boolean {
  // Match ServerMsg::valid_bye_reason, counting Unicode scalars rather than UTF-16 units.
  return Array.from(reason).length <= 160 && /[^\s\x00-\x1f\x7f-\x9f\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]/u.test(reason);
}

function duration(value: string): number | null {
  const ms = Number(value) * MS_PER_MINUTE;
  return /^[0-9]+$/.test(value) && Number.isSafeInteger(ms) && ms > 0 ? ms : null;
}

function current(session: StaffSession, item: Review): boolean {
  if (session.error || item.round !== session.roundId || item.revision !== session.revision
      || operatorScope(session) !== scope || draft.identity !== refKey(item.reference)
      || !scope || held || pending || staffReadBusy() || caseFlowPending(session)) return false;
  const opened = openedCaseRef(session);
  if (opened ? refKey(opened) !== draft.identity : !session.cases.some((row) => refKey(row.reference) === draft.identity)) return false;
  if (casePageFor(session, item.reference).error) return false;
  const page = cachedCase(session, item.reference);
  if (!page) return false;
  return targets(session, page).some((target) => target.profile === item.target.profile && target.session === item.target.session
    && target.name === item.target.name && (!target.owner || item.decision === "Lift"));
}

function confirm(item: Review, raw?: Json): Command | undefined {
  if (review !== item || !raw) return undefined;
  const session = readStaff(raw as unknown as GameplayView);
  const client = clientReport(raw);
  if (!session || !current(session, item) || client?.world_hold?.active) return undefined;
  const command = staffRequest(session, {
    kind: "participant", case: { ...item.reference }, profile: item.target.profile, action: item.decision,
  }) as Command;
  const id = objectValue(command.request)?.request_id;
  if (typeof id !== "string") return undefined;
  pending = { review: item, id, hostSeq: hostFailure(client) };
  review = null;
  return command;
}

function decisionText(action: ParticipantControl): string {
  if (action === "Lift") return words("lift_effect");
  if ("Disconnect" in action) return words("remove_effect", { session: action.Disconnect.session });
  const ms = action.Refuse.duration_ms;
  return ms === undefined ? words("permanent_effect") : words("refuse_effect", { minutes: ms / MS_PER_MINUTE });
}

function reviewPanel(session: StaffSession, item: Review): UiNode[] {
  const { target, reference, decision } = item;
  const reason = decision === "Lift" ? null : "Disconnect" in decision ? decision.Disconnect.reason : decision.Refuse.reason;
  const valid = current(session, item);
  return [
    text(`${root}/case`, words("case", { round: reference.round, id: reference.id }), ["staff-section-title"]),
    text(`${root}/target-name`, target.name, ["staff-review-target"]),
    text(`${root}/profile`, target.profile, ["staff-mono"]),
    text(`${root}/effect`, decisionText(decision), ["staff-warning"]),
    ...(reason ? [text(`${root}/public`, words("public", { reason }))] : []),
    ...(valid ? [] : [text(`${root}/stale`, words("stale"), ["staff-warning"])]),
    Stack(`${root}/review`, [
      localButton(`${root}/cancel`, S.CANCEL, () => { review = null; }),
      ...(valid ? [press(`${root}/confirm`, words("confirm"), (event, raw) => event.type === "activate" ? confirm(item, raw) : undefined, { variant: "danger" })] : []),
    ], { wrap: true, gap: 5 }),
  ];
}

function editor(session: StaffSession, page: StaffCase, target: Target): UiNode[] {
  const reason = draft.reason.trim();
  const ms = duration(draft.minutes);
  const visible = validReason(reason);
  const reasonId = `${root}/reason`;
  const minutesId = `${root}/minutes`;
  const nodes: UiNode[] = [];
  const buttons: UiNode[] = [];
  const propose = (name: string, decision: ParticipantControl | null) => {
    const enabled = !!decision && (decision === "Lift" || visible);
    buttons.push(press(`${root}/${name}`, words(name), (event) => {
      if (event.type !== "activate" || !decision || !enabled || review || draft.choice !== choiceKey(target)) return undefined;
      const proposal = { reference: freezeReference(page.reference), target, round: session.roundId, revision: session.revision, decision };
      if (!current(session, proposal)) return undefined;
      if (event.values?.reason && event.values.reason.value !== draft.reason
          || event.values?.minutes && event.values.minutes.value !== draft.minutes) return undefined;
      feedback = null;
      review = proposal;
      return undefined;
    }, {
      disabled: !enabled,
      ...(decision === "Lift" ? {} : { submitValues: { reason: reasonId, minutes: minutesId } }),
    }));
  };
  if (target.owner) {
    nodes.push(text(`${root}/owner`, participantError("staff.owner_protected"), ["staff-muted"]));
  } else {
    const reasonLabel = words("reason");
    const minutesLabel = words("minutes");
    nodes.push(
      Field(`${reasonId}/field`, reasonLabel, entry(reasonId, draft.reason, (value) => {
        draft.reason = value;
        return undefined;
      }, { label: reasonLabel })),
      Field(`${minutesId}/field`, minutesLabel, entry(minutesId, draft.minutes, (value) => {
        draft.minutes = value;
        return undefined;
      }, { label: minutesLabel })),
    );
    if (!visible) nodes.push(text(`${root}/invalid-reason`, words("reason_hint"), ["staff-muted"]));
    if (ms === null) nodes.push(text(`${root}/invalid-time`, words("time_hint"), ["staff-warning"]));
    if (target.session) propose("remove", { Disconnect: { session: target.session, reason } });
    propose("refuse", ms === null ? null : { Refuse: { reason, duration_ms: ms } });
    propose("permanent", { Refuse: { reason } });
  }
  propose("lift", "Lift");
  nodes.push(Stack(`${root}/decisions`, buttons, { gap: 5, wrap: true }));
  return nodes;
}

function controls(session: StaffSession, item: StaffCase | null, page: StaffCase | null): UiNode[] {
  const identity = refKey(item?.reference);
  if (identity !== draft.identity) {
    draft = freshDraft(identity);
    review = null;
  }
  if (pending) {
    const { reference } = pending.review;
    return [
      text(`${root}/pending`, words("waiting", { profile: shortProfileId(pending.review.target.profile) }), ["staff-muted"]),
      press(`${root}/check`, words("check"), () => pending && authorized(session)
        ? refresh(session, reference, words("unknown")) : undefined),
    ];
  }
  if (review) return reviewPanel(session, review);
  if (caseFlowPending(session) || staffReadBusy()) return [text(`${root}/loading`, words("loading"), ["staff-muted"])];
  const { chosen, nodes } = targetPicker(`${root}/target`, session, item, page, draft, (next) => {
    if (next.choice !== draft.choice) {
      draft = freshDraft(identity);
      feedback = null;
    }
    draft.choice = next.choice;
    draft.filter = next.filter;
  });
  if (!chosen && draft.choice) draft = { ...freshDraft(identity), filter: draft.filter };
  if (chosen?.session) {
    nodes.push(press(`${root}/create`, S.CREATE_CASE, (_, raw) => {
      const live = raw && readStaff(raw as unknown as GameplayView);
      if (!live || operatorScope(live) !== scope || !scope || staffReadBusy() || caseFlowPending(live)
          || choiceKey(chosen) !== draft.choice
          || !live.profiles.some((card) => card.id === chosen.profile && card.session === chosen.session)) return undefined;
      return createCaseRequest(live, accountRef(chosen.profile)) as Command;
    }, { variant: "ghost" }));
  }
  if (item && !page) {
    nodes.push(press(`${root}/open`, words("open"), () => openCaseRequest(session, item) as Command));
  } else if (held) {
    nodes.push(text(`${root}/hold`, words("hold"), ["staff-warning"]));
  } else if (page && chosen) {
    nodes.push(...editor(session, page, chosen));
  }
  return nodes;
}

function history(row: ParticipantCaseEntry, index: number): UiNode {
  const event = row.event;
  const outcome = row.state === "succeeded" && event ? words("event", { round: event.round, event: event.id })
    : row.state === "failed" ? participantError(row.error)
    : row.state === "pending" ? words("pending") : words("unknown");
  const action = row.action;
  const reason = action === "Lift" ? null : "Disconnect" in action ? action.Disconnect.reason : action.Refuse.reason;
  const summary = action === "Lift" ? words("lift") : "Disconnect" in action
    ? words("removal", { session: action.Disconnect.session })
    : action.Refuse.duration_ms === undefined ? words("permanent")
    : action.Refuse.duration_ms % MS_PER_MINUTE === 0 ? words("refuse_min", { minutes: action.Refuse.duration_ms / MS_PER_MINUTE })
    : words("refuse_ms", { ms: action.Refuse.duration_ms });
  const id = `${root}/history/${index}`;
  return Stack(id, [
    text(`${id}/by`, words("by", { at: row.at, author: shortProfileId(row.author), profile: shortProfileId(row.profile) }), ["staff-mono"]),
    text(`${id}/action`, summary),
    ...(reason ? [text(`${id}/public`, words("reason_record", { reason }), ["staff-muted"])] : []),
    text(`${id}/result`, outcome, [row.state === "succeeded" && event ? "staff-good" : "staff-warning"]),
  ], { dir: "column", gap: 3 });
}

/** The list's anchor summary alone never enables a decision or supplies history. */
export function participantPanel(session: StaffSession, item: StaffCase | null): UiNode[] {
  const ref = item?.reference;
  const page = ref && ref.kind === "case" && isDecimalId(ref.id) && ref.id !== "0"
    && !casePageFor(session, ref).error ? cachedCase(session, ref) : null;
  const nodes: UiNode[] = [];
  if (authorized(session)) {
    const notice = feedback && refKey(feedback.reference) === refKey(ref) ? feedback : null;
    nodes.push(Card(root, [
      text(`${root}/heading`, words("heading"), ["staff-section-title"]),
      text(`${root}/scope`, words("scope"), ["staff-muted"]),
      ...(notice ? [text(`${root}/result`, notice.message, [notice.success ? "staff-good" : "staff-warning"])] : []),
      ...controls(session, item, page),
    ], { cls: ["staff-outcome"] }));
  }
  if (page?.participantActions?.length) {
    const identity = refKey(ref);
    const rows = page.participantActions;
    if (historyOffset.identity !== identity || historyOffset.start >= rows.length) historyOffset = { identity, start: 0 };
    const { start } = historyOffset;
    const end = rows.length - start;
    nodes.push(Card(`${root}/history`, [
      text(`${root}/history/title`, words("history"), ["staff-section-title"]),
      ...rows.slice(Math.max(0, end - HISTORY_PAGE), end).reverse().map(history),
      ...(start ? [localButton(`${root}/newer`, words("newer"), () => { historyOffset.start = start - HISTORY_PAGE; })] : []),
      ...(end > HISTORY_PAGE ? [localButton(`${root}/older`, words("older"), () => { historyOffset.start = start + HISTORY_PAGE; })] : []),
    ], { cls: ["staff-outcome"] }));
  }
  return nodes;
}
