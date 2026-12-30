import type { UiNode } from "@lunatic/ui";
import { Card, Divider, Field, LabeledList, Section, Stack, Table } from "@lunatic/ui";
import { tfs } from "../strings";
import { entry, press, text } from "../view";
import { localButton as localPress, nativePress as staffPress } from "./shared/actions";
import { createCasePress, inspectPress, openCasePress, profileActionCard, staffLocal } from "./actions";
import type { StaffCase, StaffEntity, StaffEvent, StaffRef, StaffSession } from "./model";
import { entityFor, profileFor, refKey, shortProfileId } from "./model";
import { participantPanel } from "./cases/participant";
import { CASE_PAGE_SIZE, CASE_TEXT_LIMIT, caseHistory, caseText, caseWindow, restartCasePages, type CaseWindow } from "./cases/pages";
import { profileDrill } from "./profile";
import {
  allCaseEvents, cachedCase, caseAccountIds, caseAnchorRefs, caseEventRefs, caseId, caseLabel, caseListFor, casePageFor, caseQuery, caseRef,
  casesQuery, contextPageFor, contextQuery, eventMatchesRef, eventRef, pageFor, responseProfileFor, sameRef, uniqueRefs,
  MAX_CASE_NESTED_ROWS, MAX_CONTEXT_ROWS, withResponseProfileBatch,
} from "./cases/records";
import { recordsRequest, staffRequest } from "./shared/actions";
import { keepStaffSelection, openedCase, openedCaseRef } from "./flows";
import * as S from "./strings";

export function casesWorkspace(session: StaffSession): UiNode {
  const state = staffLocal(session);
  const page = caseListFor(session);
  const cases = page.items ?? session.cases;
  const opened = openedCaseRef(session);
  const current = opened
    ? cases.find((item) => sameRef(item.reference, opened)) ?? openedCase(session)
    : cases.find((item) => caseId(item) === state.selectedCaseId) ?? cases[0];
  const selected = current ? cachedCase(session, current.reference) ?? current : null;
  const evidence = selected ? orderedEvidence(session, selected) : null;
  const rail = caseRail(session, selected, page, evidence);
  const allRows = selected ? allCaseEvents(session, selected) : [];
  const timeline = caseTimeline(session, selected, allRows, evidence);
  return {
    id: "staff/cases/layout", type: "row", class: ["staff-cases-layout"],
    // The shell's inspector toggle is also the compact rail collapse affordance.
    children: [rail, timeline, ...(state.inspectorOpen ? [evidenceInspector(session, selected, allRows)] : [])],
  };
}

interface CaseEvidence {
  anchors: CaseWindow<StaffRef>;
  refs: CaseWindow<StaffRef>;
}

function caseRail(
  session: StaffSession,
  selected: StaffCase | null,
  page: ReturnType<typeof caseListFor>,
  evidence: CaseEvidence | null,
): UiNode {
  const state = staffLocal(session);
  const cases = page.items ?? session.cases;
  const selectedId = selected ? caseId(selected) : null;
  const all = selected && !cases.some((item) => caseId(item) === selectedId) ? [selected, ...cases] : cases;
  const query = state.query.trim().toLowerCase();
  const filter = entry("staff/cases/filter", state.query, (value) => { state.query = value; return undefined; },
    { label: tfs("ui.staff.case_list.filter"), cls: ["staff-case-filter"] });
  const buttons: UiNode[] = [];
  for (const item of all) {
    const id = caseId(item);
    const label = caseLabel(item);
    if (query && !`${id} ${label}`.toLowerCase().includes(query)
        && !item.anchorHistory.some((ref) => ref.kind === "account" && ref.id.includes(query))) continue;
    buttons.push(openCasePress(`staff/cases/select/${id || buttons.length}`, `${id} · ${label}`, session, item, { variant: selectedId === id ? "selected" : "default", cls: ["staff-case-button"] }));
  }
  return Card("staff/cases/rail", [
    textNode("staff/cases/rail/kicker", S.CASE_CONTEXT, "staff-eyebrow"),
    textNode("staff/cases/rail/title", S.CASES, "staff-title"),
    filter,
    staffPress("staff/cases/rail/first", page.items ? tfs("ui.staff.case_list.first") : tfs("ui.staff.case_list.browse"), session, casesQuery(), { variant: "ghost" }),
    page.next ? staffPress("staff/cases/rail/load-more", tfs("ui.staff.case_list.next"), session, casesQuery(page.next), { variant: "ghost" }) : null,
    page.error ? textNode("staff/cases/rail/error", S.REQUEST_FAILED(page.error), "staff-warning") : null,
    ...buttons,
    buttons.length ? null : textNode("staff/cases/rail/empty", S.NO_CASE, "staff-muted"),
    Divider("staff/cases/rail/divider"),
    Section("staff/cases/rail/records", S.ASSOCIATED, evidence
      ? associatedRecords(session, evidence.refs, state.selectedRef)
      : [textNode("staff/cases/rail/no-case", S.CHOOSE_CASE, "staff-muted")]),
  ].filter(Boolean) as UiNode[], { cls: ["staff-case-rail"] });
}

function associatedRecords(session: StaffSession, refs: CaseWindow<StaffRef>, chosen: StaffRef | null): UiNode[] {
  if (!refs.items.length) return [textNode("staff/cases/rail/empty-records", S.NO_RECORDS, "staff-muted")];
  const navigation = refs.navigation("staff/cases/rail/page", S.ASSOCIATED);
  return [
    ...(navigation ? [navigation] : []),
    ...refs.items.map((ref, index) => caseRecordButton(`staff/cases/rail/ref/${refs.start + index}`, ref, sameRef(chosen ?? undefined, ref), session)),
  ];
}

/** Accounts, Minds, bodies, objects and exact event refs keep a stable order. */
function orderedEvidence(session: StaffSession, item: StaffCase): CaseEvidence {
  const anchors = caseAnchorRefs(session, item);
  const linked = [...anchors, ...item.attachments];
  const accounts = linked.filter((ref) => ref.kind === "account");
  const minds = linked.filter((ref) => ref.kind === "mind");
  const bodies = linked.filter((ref) => ref.kind === "body");
  const entities = linked.filter((ref) => ref.kind !== "account" && ref.kind !== "mind" && ref.kind !== "body" && ref.kind !== "event");
  const events = caseEventRefs(session, item);
  const refs = uniqueRefs([...accounts, ...minds, ...bodies, ...entities, ...anchors.filter((ref) => ref.kind === "event"), ...events]);
  const state = staffLocal(session);
  return { anchors: caseWindow(state, item, "anchors", anchors), refs: caseWindow(state, item, "references", refs) };
}

function caseTimeline(session: StaffSession, item: StaffCase | null, allRows: StaffEvent[], evidence: CaseEvidence | null): UiNode {
  const state = staffLocal(session);
  if (!item || !evidence) return Card("staff/cases/timeline", [
    ...participantPanel(session, null),
    textNode("staff/cases/timeline/empty-case", S.CHOOSE_CASE, "staff-muted"),
  ], { cls: ["staff-case-timeline"] });
  const filter = state.recordFilter;
  const rows = filter ? allRows.filter((event) => eventMatchesRef(event, filter, session.roundId)) : allRows;
  const visible = caseWindow(state, item, "events", rows);
  const target = caseRef(session, item);
  const { anchors } = evidence;
  const page = target ? casePageFor(session, target) : pageFor(session, "case");
  // The displayed row may be outside the live snapshot. Open it before the
  // first read so later decisions remain bound to that exact case.
  const refresh = !target ? null : openedCaseRef(session)
    ? press("staff/cases/timeline/query", S.ALL_RECORDS, () => {
      restartCasePages(state);
      return staffRequest(session, caseQuery(session, item));
    }, { variant: "ghost" })
    : openCasePress("staff/cases/timeline/query", S.ALL_RECORDS, session, item, { variant: "ghost" });
  const anchor = item.anchorHistory[0] ?? null;
  const contextPages = anchors.items.map((ref) => ({ ref, page: contextPageFor(session, ref) }));
  const fullCase = item.addressedEvents.length >= MAX_CONTEXT_ROWS || item.attachments.length >= MAX_CONTEXT_ROWS
    || [item.notes, item.statuses, item.outcomes, item.participantActions].some((rows) => rows.length >= MAX_CASE_NESTED_ROWS);
  return Card("staff/cases/timeline", [
    Stack("staff/cases/timeline/head", [
      textNode("staff/cases/timeline/kicker", S.HISTORY, "staff-eyebrow"),
      textNode("staff/cases/timeline/title", `${caseId(item)} · ${caseLabel(item)}`, "staff-section-title"),
      textNode("staff/cases/timeline/count", S.RECORD_COUNT(rows.length, allRows.length), "staff-muted"),
      refresh,
    ].filter(Boolean) as UiNode[], { cls: ["staff-timeline-heading"], gap: 6, align: "center", wrap: true }),
    fullCase ? textNode("staff/cases/timeline/case-limit", tfs("ui.staff.case_page.case_limit", { limit: MAX_CASE_NESTED_ROWS }), "staff-muted") : null,
    anchors.navigation("staff/cases/timeline/subject-page", S.ANCHOR_HISTORY),
    anchors.items.length ? Stack("staff/cases/timeline/anchors", anchors.items.map((ref, index) =>
      contextPress(`staff/cases/timeline/anchor/${anchors.start + index}`, `${S.ALL_RECORDS} · ${refCaption(session, ref)}`, session, ref)),
      { cls: ["staff-action-row"], gap: 4, wrap: true }) : null,
    contextPages.some(({ page }) => page.rows.length >= MAX_CONTEXT_ROWS)
      ? textNode("staff/cases/timeline/context-limit", tfs("ui.staff.case_page.context_limit", { limit: MAX_CONTEXT_ROWS }), "staff-muted") : null,
    ...participantPanel(session, item),
    evidenceChain(session, allRows, evidence),
    filter ? Stack("staff/cases/timeline/filter", [
      textNode("staff/cases/timeline/filter/text", refCaption(session, filter), "staff-muted"),
      localPress("staff/cases/timeline/filter/clear", S.ALL_RECORDS, () => { state.recordFilter = null; }, { variant: "ghost" }),
    ], { cls: ["staff-filter-banner"], gap: 5, align: "center", wrap: true }) : null,
    visible.navigation("staff/cases/timeline/page", S.HISTORY),
    rows.length ? Table("staff/cases/timeline/table", ["auto", "1fr", "1fr", "1fr"],
      withResponseProfileBatch(session, (profileForId) => visible.items.map((event) => eventRow(session, event, state.selectedRef, profileForId))),
      { header: [S.TIME, S.ACTION_TARGET, S.INCLUSION, S.ACCOUNT_PROFILE] }) : textNode("staff/cases/timeline/empty", S.EMPTY_FILTER, "staff-muted"),
    page.error ? textNode("staff/cases/timeline/error", page.error, "staff-warning") : null,
    page.next && target ? staffPress("staff/cases/timeline/load-more", tfs("ui.staff.case_page.more_case"), session, caseQuery(session, item, page.next), { variant: "ghost" }) : null,
    ...contextPages.flatMap(({ ref, page }, index) => page.next
      ? [staffPress(`staff/cases/timeline/context-load-more/${anchors.start + index}`,
        tfs("ui.staff.case_page.more_context", { subject: refCaption(session, ref) }), session, contextQuery(session, ref, page.next), { variant: "ghost" })]
      : []),
    itemActions(session, target, anchor, state.selectedRef),
  ].filter(Boolean) as UiNode[], { cls: ["staff-case-timeline"] });
}

function contextPress(id: string, caption: string, session: StaffSession, anchor: StaffRef): UiNode {
  return press(id, caption, () => {
    const state = staffLocal(session);
    state.selectedRef = { ...anchor };
    state.recordFilter = null;
    restartCasePages(state, "events");
    return staffRequest(session, contextQuery(session, anchor));
  }, { variant: "ghost" });
}

function eventRow(
  session: StaffSession,
  event: StaffEvent,
  chosen: StaffRef | null,
  responseProfileForId: (id: string) => ReturnType<typeof profileFor>,
): UiNode[] {
  const target = eventRef(session, event);
  // A sequence can recur in a second round on the same page.
  const id = event.reference.round === session.roundId
    ? `staff/cases/event/${event.id}` : `staff/cases/event/${event.reference.round}-${event.id}`;
  if (!target) return [textNode(`${id}/time`, event.time, "staff-mono")];
  const selected = !!chosen && chosen.round === target.round && chosen.kind === target.kind && chosen.id === target.id;
  const adminProfileId = (event as StaffEvent & { adminProfileId?: string }).adminProfileId;
  const identityId = event.admin ? adminProfileId ?? event.accountId : event.accountId;
  const profile = accountProfile(session, identityId, responseProfileForId);
  const actor = event.actor || event.actorMind || event.actorBody || S.RECORD_ONLY;
  const identity = profile
    ? profileActionCard(`${id}/profile`, session, profile, event.admin ? S.ADMIN : `${S.ACTOR} · ${actor}`)
    : unknownAccount(`${id}/profile`, identityId);
  return [
    inspectPress(id, event.time, session, target, { variant: selected ? "selected" : "ghost", cls: ["staff-event-time"] }),
    Stack(`${id}/action`, [
      textNode(`${id}/action/name`, event.action, "staff-event-action"),
      event.target ? textNode(`${id}/action/target`, `${S.ACTION_TARGET} · ${event.target}`, "staff-event-actor") : null,
      textNode(`${id}/action/actor`, `${S.ACTOR} · ${actor}`, "staff-event-actor"),
      textNode(`${id}/action/mind`, `${S.MIND} · ${event.actorMind || S.RECORD_ONLY}`, "staff-event-actor"),
    ].filter(Boolean) as UiNode[], { dir: "column", gap: 2 }),
    textNode(`${id}/reason`, event.includedThrough || event.reason || S.EXACT_EVENT, "staff-muted"),
    identity,
  ];
}

/** Keep missing account metadata legible without displaying a full profile id. */
function unknownAccount(id: string, accountId: string | undefined): UiNode {
  const short = accountId ? shortProfileId(accountId) : S.RECORD_ONLY;
  return Card(id, [
    textNode(`${id}/name`, S.NO_ACCOUNT, "staff-muted"),
    textNode(`${id}/id`, short, "staff-mono"),
  ], { cls: ["staff-profile", "staff-profile-empty"] });
}

function evidenceChain(session: StaffSession, allRows: StaffEvent[], { anchors, refs }: CaseEvidence): UiNode {
  const anchor = anchors.items[0];
  const navigation = refs.navigation("staff/cases/chain/page", S.ANCHOR_HISTORY);
  return Card("staff/cases/chain", [
    textNode("staff/cases/chain/title", anchor ? `${S.ANCHOR_HISTORY} · ${refCaption(session, anchor)}` : S.ANCHOR_HISTORY, "staff-eyebrow"),
    ...(navigation ? [navigation] : []),
    Stack("staff/cases/chain/refs", refs.items.map((ref, index) =>
      caseRecordButton(`staff/cases/chain/ref/${refs.start + index}`, ref, false, session)), { cls: ["staff-chain"], gap: 4, wrap: true }),
    textNode("staff/cases/chain/source", S.SOURCE_ROWS(allRows.length), "staff-muted"),
  ], { cls: ["staff-evidence-chain"] });
}

function caseRecordButton(id: string, ref: StaffRef, selected: boolean, session: StaffSession): UiNode {
  const caption = refCaption(session, ref);
  return inspectPress(id, caption, session, ref, { variant: selected ? "selected" : "default", cls: ["staff-record-button"] });
}

function refCaption(session: StaffSession, ref: StaffRef): string {
  if (ref.kind === "event" && ref.round !== session.roundId)
    return tfs("ui.staff.case_page.event", { round: ref.round, id: ref.id });
  const profile = ref.kind === "account" ? accountProfile(session, ref.id) : null;
  return ref.kind === "account"
    ? `${profile?.username ?? S.NO_ACCOUNT} · ${shortId(ref.id)}`
    : `${ref.label ?? ref.kind} · ${ref.id}`;
}

function shortId(id: string): string {
  return id.length > 14 ? `${id.slice(0, 6)}…${id.slice(-4)}` : id;
}

function accountProfile(
  session: StaffSession,
  id: string | undefined,
  responseLookup?: (id: string) => ReturnType<typeof profileFor>,
): ReturnType<typeof profileFor> {
  const response = id ? (responseLookup ? responseLookup(id) : responseProfileFor(session, id)) : null;
  return response ?? profileFor(session, id);
}

function itemActions(session: StaffSession, target: StaffRef | null, anchor: StaffRef | null, selected: StaffRef | null): UiNode {
  const actions: UiNode[] = [];
  if (anchor) actions.push(createCasePress("staff/cases/create", S.CREATE_CASE, session, anchor, { variant: "ghost" }));
  if (target && selected?.kind === "event") actions.push(staffPress("staff/cases/attach", S.ATTACH, session, recordsRequest("attach", { case: target, event: selected }), { variant: "primary" }));
  if (target) actions.push(localPress("staff/cases/outcome", S.OUTCOME, () => {
    keepStaffSelection(session);
    const state = staffLocal(session);
    state.selectedRef = target;
    state.inspectorOpen = true;
  }, { variant: "ghost" }));
  return Stack("staff/cases/actions", actions, { cls: ["staff-action-row"], gap: 5 });
}

function evidenceInspector(session: StaffSession, item: StaffCase | null, allRows: StaffEvent[]): UiNode {
  const state = staffLocal(session);
  const ref = state.selectedRef;
  if (ref?.kind === "account") return profileDrill(session, ref.id);
  const entity = ref?.kind === "entity" || ref?.kind === "body" ? entityFor(session, ref.id) : null;
  const profile = entity?.accountId ? accountProfile(session, entity.accountId) : null;
  const event = ref?.kind === "event" && item ? allRows.find((row) => row.reference.round === ref.round && row.id === ref.id) : null;
  const target = item ? caseRef(session, item) : null;
  return Card("staff/cases/evidence", [
    textNode("staff/cases/evidence/kicker", S.INSPECTOR, "staff-eyebrow"),
    textNode("staff/cases/evidence/title", ref ? refCaption(session, ref) : S.SELECT_TARGET, "staff-target-name"),
    ...(item ? caseText("staff/cases/evidence/case", item.status || S.OPEN_CASE, "staff-muted") : []),
    ref ? Stack("staff/cases/evidence/actions", [target && event ? staffPress("staff/cases/evidence/attach", S.ATTACH, session, recordsRequest("attach", { case: target, event: ref }), { variant: "primary" }) : null, createCasePress("staff/cases/evidence/create", S.CREATE_CASE, session, ref, { variant: "ghost" })].filter(Boolean) as UiNode[], { cls: ["staff-action-row"], gap: 5 }) : null,
    entity ? entityInspector(entity) : null,
    event ? eventInspector(event) : null,
    profile ? profileActionCard("staff/cases/evidence/profile", session, profile, S.RECORD_ONLY) : null,
    ref?.kind === "event" && !event ? textNode("staff/cases/evidence/event-unavailable", S.NO_HISTORY, "staff-warning") : null,
    item ? workflow(session, item, target) : null,
    !ref ? textNode("staff/cases/evidence/hint", S.INSPECT_HINT, "staff-muted") : null,
  ].filter(Boolean) as UiNode[], { cls: ["staff-evidence-inspector"] });
}

function entityInspector(entity: StaffEntity): UiNode {
  return Section("staff/cases/entity", S.PROPERTIES, [LabeledList("staff/cases/entity/values", [{ label: S.KIND, value: entity.kind }, { label: S.STATE, value: entity.state }, { label: S.LOCATION, value: entity.location }, { label: S.BODY, value: entity.bodyId }])], { cls: ["staff-entity-inspector"] });
}

function eventInspector(event: StaffEvent): UiNode {
  return Section("staff/cases/event-inspector", S.AUDIT, [LabeledList("staff/cases/event-inspector/values", [{ label: S.ACTOR, value: event.actor }, { label: S.MIND, value: event.actorMind }, { label: S.BODY, value: event.actorBody }, { label: S.OPERATOR, value: event.operator }, { label: S.ADMIN, value: event.admin ? S.TRUE : S.FALSE }, { label: S.RESULT, value: event.result }])], { cls: ["staff-event-inspector"] });
}

function workflow(session: StaffSession, item: StaffCase, target: StaffRef | null): UiNode {
  const state = staffLocal(session);
  const id = caseId(item);
  const key = refKey(item.reference);
  const noteKey = `case:${key}:note`;
  const statusKey = `case:${key}:status`;
  const note = state.drafts[noteKey] ?? "";
  const current = item.status ?? S.OPEN_CASE;
  const status = state.drafts[statusKey] ?? (current.length <= CASE_TEXT_LIMIT ? current : "");
  const accounts = caseAccountIds(item);
  const recipients = accounts.filter((account) => state.drafts[`recipient:${key}:${account}`] !== "off");
  const noteLabel = tfs("ui.staff.participant.private_note");
  const noteField = entryNode(`staff/cases/workflow/${id}/note`, note, (value) => { state.drafts[noteKey] = value; }, noteLabel);
  return Card(`staff/cases/workflow/${id}`, [
    textNode(`staff/cases/workflow/${id}/heading`, S.RECORDS, "staff-section-title"),
    ...caseHistory(state, item, "notes", noteLabel),
    session.participantControl ? Field(`${noteField.id}/field`, noteLabel, noteField) : noteField,
    target ? staffPress(`staff/cases/workflow/${id}/note/save`, session.participantControl ? S.SAVE_NOTE : S.RECORDS, session, recordsRequest("note", { case: target, text: note }), { variant: "ghost", disabled: !note.trim() }) : null,
    entryNode(`staff/cases/workflow/${id}/status`, status, (value) => { state.drafts[statusKey] = value; }, S.STATUS),
    target ? staffPress(`staff/cases/workflow/${id}/status/save`, S.STATUS, session, recordsRequest("status", { case: target, value: status, recipients: accounts }), { variant: "ghost" }) : null,
    recipientControls(item, accounts, state),
    target ? outcomeFields(session, item, target, recipients) : null,
    ...caseHistory(state, item, "statuses", S.STATUS),
    ...caseHistory(state, item, "outcomes", S.OUTCOME),
  ].filter(Boolean) as UiNode[], { cls: ["staff-outcome"] });
}

function entryNode(id: string, value: string, save: (value: string) => void, caption: string): UiNode {
  return entry(id, value, (next) => { save(next); return undefined; }, { label: caption });
}

function recipientControls(item: StaffCase, ids: string[], state: ReturnType<typeof staffLocal>): UiNode | null {
  if (!ids.length) return null;
  const page = caseWindow(state, item, "recipients", ids);
  const key = refKey(item.reference);
  const root = `staff/cases/recipients/${caseId(item)}`;
  const navigation = page.navigation(`${root}/page`, tfs("ui.staff.case_page.recipients"));
  return Stack(root, [
    ...(navigation ? [navigation] : []),
    ...page.items.map((id, index) => {
      const draft = `recipient:${key}:${id}`;
      const selected = state.drafts[draft] !== "off";
      return localPress(`staff/cases/recipient/${caseId(item)}/${page.start + index}`, shortProfileId(id), () => {
        state.drafts[draft] = selected ? "off" : "on";
      }, { variant: selected ? "selected" : "default", label: id, tooltip: id });
    }),
  ], { cls: ["staff-action-row"], gap: 4, wrap: true });
}

function outcomeFields(session: StaffSession, item: StaffCase, target: StaffRef, recipients: string[]): UiNode {
  const state = staffLocal(session);
  const id = caseId(item);
  const key = refKey(item.reference);
  const valueKey = `outcome:${key}:value`;
  const reasonKey = `outcome:${key}:reason`;
  const labelKey = `outcome:${key}:label`;
  // Only prefill a complete, editable outcome. Longer records remain readable in history.
  const prior = item.outcome;
  const preset = prior && [prior.label, prior.reason, prior.duration].every((field) => !field || field.length <= CASE_TEXT_LIMIT)
    ? prior : undefined;
  const value = state.drafts[valueKey] ?? preset?.label ?? "";
  const reason = state.drafts[reasonKey] ?? preset?.reason ?? "";
  const label = state.drafts[labelKey] ?? preset?.duration ?? "";
  const summary = recipients.length > CASE_PAGE_SIZE ? tfs("ui.staff.case_page.selected", { count: recipients.length }) : recipients.map(shortProfileId).join(" · ");
  return Stack(`staff/cases/outcome/${id}`, [
    textNode(`staff/cases/outcome/${id}/heading`, S.OUTCOME, "staff-section-title"),
    entryNode(`staff/cases/outcome/${id}/value`, value, (next) => { state.drafts[valueKey] = next; }, S.OUTCOME),
    entryNode(`staff/cases/outcome/${id}/label`, label, (next) => { state.drafts[labelKey] = next; }, S.OUTCOME_LABEL),
    entryNode(`staff/cases/outcome/${id}/reason`, reason, (next) => { state.drafts[reasonKey] = next; }, S.OPERATOR_REASON),
    textNode(`staff/cases/outcome/${id}/recipients`, summary, "staff-mono"),
    staffPress(`staff/cases/outcome/${id}/save`, S.SAVE_OUTCOME, session, recordsRequest("outcome", { case: target, value, reason, label, recipients }), { variant: "primary", disabled: !value.trim() }),
  ], { cls: ["staff-action-row"], gap: 4, wrap: true });
}

function textNode(id: string, value: unknown, cls?: string): UiNode {
  return text(id, value, cls ? [cls] : undefined);
}
