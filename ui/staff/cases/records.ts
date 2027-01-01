import type { Json } from "@lunatic/ui";
import type { ParticipantCaseEntry, ParticipantControl, StaffCase, StaffEntity, StaffEvent, StaffProfile, StaffRef, StaffSession } from "../model";
import { caseTitle, isDecimalId, isProfileId, readRef } from "../model";
import { refKey } from "../../refs";
import { admitStaffReadResponse, canonical } from "../profile/read-intents";
import { historicalEventPresentation } from "../shared/presentation";
import { caseReference, compareEventOrder, eventReference } from "../shared/records";

type ObjectValue = Record<string, unknown>;

export interface RecordPage {
  items: ObjectValue[];
  next: string | null;
  error: string | null;
  loading: boolean;
}

interface CaseListPage {
  /** Null uses the live snapshot. An empty array is a real directory result. */
  items: StaffCase[] | null;
  next: string | null;
  error: string | null;
  limit: number;
}

export interface ContextPage {
  rows: StaffEvent[];
  fullRows: ObjectValue[];
  profiles: StaffProfile[];
  next: string | null;
  error: string | null;
  loading: boolean;
}

/** Session-local limits keep historical reads useful without growing forever. */
export const DEFAULT_RECORD_LIMIT = 64;
export const MAX_CONTEXT_ENTRIES = 64;
export const MAX_CASE_ENTRIES = 64;
export const MAX_CONTEXT_ROWS = 1000;
export const MAX_CONTEXT_PROFILES = 256;
export const MAX_CASE_NESTED_ROWS = 1000;

export const objectValue = (value: unknown): ObjectValue | null =>
  value && typeof value === "object" && !Array.isArray(value) ? value as ObjectValue : null;

function boundedObjectRows(value: unknown): ObjectValue[] {
  return Array.isArray(value)
    ? value.slice(-MAX_CASE_NESTED_ROWS).map(objectValue).filter((item): item is ObjectValue => !!item)
    : [];
}

export const stringValue = (value: unknown, fallback = ""): string =>
  typeof value === "string" || typeof value === "number" ? String(value) : fallback;

export function readRefs(value: unknown, round: string): StaffRef[] {
  if (!Array.isArray(value)) return [];
  return value.slice(0, MAX_CONTEXT_ROWS).map((item) => readRef(item, round)).filter((item): item is StaffRef => !!item);
}

export { readRef, refKey };

export function uniqueRefs(refs: StaffRef[]): StaffRef[] {
  const records = new Map<string, StaffRef>();
  for (const ref of refs) records.set(refKey(ref), ref);
  return [...records.values()];
}

export function caseRef(session: StaffSession, item: StaffCase): StaffRef | null {
  const reference = readRef(item.reference, session.roundId);
  if (reference?.kind === "case" && reference.id !== "0") return caseReference(item);
  return null;
}

export function caseId(item: StaffCase): string {
  return item.id;
}

export function caseLabel(item: StaffCase): string {
  return item.title;
}

function participantAction(value: unknown): ParticipantControl | null {
  if (value === "Lift") return value;
  const raw = objectValue(value);
  if (!raw || Object.keys(raw).length !== 1) return null;
  const disconnect = objectValue(raw.Disconnect);
  if (disconnect && isDecimalId(disconnect.session) && typeof disconnect.reason === "string") {
    return { Disconnect: { session: disconnect.session, reason: disconnect.reason } };
  }
  const refuse = objectValue(raw.Refuse);
  if (!refuse || typeof refuse.reason !== "string") return null;
  // The stored form uses null for an indefinite refusal. A command omits it.
  const { reason, duration_ms } = refuse;
  if (duration_ms == null) return { Refuse: { reason } };
  return typeof duration_ms === "number" && Number.isSafeInteger(duration_ms) && duration_ms > 0
    ? { Refuse: { reason, duration_ms } }
    : null;
}

function participantEntry(row: ObjectValue): ParticipantCaseEntry | null {
  const { request_id, author, profile, at, state } = row;
  if (typeof request_id !== "string" || !request_id || !isProfileId(author) || !isProfileId(profile)
    || typeof at !== "number" || !Number.isSafeInteger(at) || at < 0
    || (state !== "pending" && state !== "unknown" && state !== "succeeded" && state !== "failed")) return null;
  const action = participantAction(row.action);
  const event = readRef(row.event);
  const error = typeof row.error === "string" ? row.error : null;
  if (!action || (state === "succeeded" ? event?.kind !== "event" || error !== null : row.event != null)
    || (state === "failed" && !error)) return null;
  return { request_id, author, profile, at, action, state, event, error };
}

/** Parse one response case without weakening the model's wire validation. */
export function caseFromRaw(value: unknown, round: string): StaffCase | null {
  const raw = objectValue(value);
  const reference = readRef(raw?.reference, round);
  if (!raw || !reference || reference.kind !== "case" || reference.id === "0") return null;
  const anchors = readRefs(raw.direct_anchor_history, round);
  const addressed = readRefs(raw.case_addressed_events, round).filter((ref) => ref.kind === "event");
  const attachments = readRefs(raw.attachments, round);
  const notes = boundedObjectRows(raw.notes);
  const statuses = boundedObjectRows(raw.statuses);
  const outcomes = boundedObjectRows(raw.outcomes);
  const participantActions = boundedObjectRows(raw.participant_actions)
    .map(participantEntry).filter((entry): entry is ParticipantCaseEntry => !!entry);
  const refs = uniqueRefs([...anchors, ...attachments]);
  const accounts = refs.filter((ref) => ref.kind === "account").map((ref) => ref.id).filter(isProfileId);
  const minds = refs.filter((ref) => ref.kind === "mind").map((ref) => ref.id).filter(isDecimalId);
  const events = addressed.filter((ref) => isDecimalId(ref.id) && ref.round !== "");
  const latest = outcomes.at(-1);
  const outcome = latest && typeof latest.value === "string"
    ? {
      label: latest.value,
      ...(typeof latest.label === "string" ? { duration: latest.label } : {}),
      ...(typeof latest.reason === "string" ? { reason: latest.reason } : {}),
      ...(Array.isArray(latest.recipients) ? { accountIds: latest.recipients.filter(isProfileId) } : {}),
    }
    : undefined;
  return {
    reference,
    id: reference.id,
    title: caseTitle(raw.label, reference.id, anchors),
    ...(typeof raw.created_at === "number" ? { createdAt: raw.created_at } : {}),
    ...(typeof raw.status === "string" ? { status: raw.status } : {}),
    anchorHistory: anchors,
    addressedEvents: addressed,
    attachments,
    notes,
    statuses,
    outcomes,
    participantActions,
    ...(refs.length ? { entityRefs: refs } : {}),
    ...(accounts.length ? { accountIds: accounts } : {}),
    ...(minds.length ? { mindIds: minds } : {}),
    ...(events.length ? { eventRefs: events } : {}),
    ...(outcome ? { outcome } : {}),
  };
}

export function caseAccountIds(item: StaffCase): string[] {
  const ids = [...(item.accountIds ?? [])].map(String);
  for (const ref of item.anchorHistory ?? []) if (ref.kind === "account" && isProfileId(ref.id)) ids.push(ref.id);
  for (const ref of item.attachments ?? []) if (ref.kind === "account" && isProfileId(ref.id)) ids.push(ref.id);
  return [...new Set(ids.filter(isProfileId))];
}

export function caseAnchorRefs(session: StaffSession, item: StaffCase): StaffRef[] {
  void session;
  return uniqueRefs(item.anchorHistory ?? []);
}

export function caseEventRefs(session: StaffSession, item: StaffCase): StaffRef[] {
  const refs = [
    ...(item.addressedEvents ?? []),
    ...(item.attachments ?? []),
  ];
  void session;
  return uniqueRefs(refs.filter((ref) => ref.kind === "event"));
}

export function eventRef(session: StaffSession, event: StaffEvent): StaffRef | null {
  // An event's address is its server `{round, event, seq}`. Never derive one from a row index.
  return event.id ? eventReference(event) : null;
}

export function eventFrom(value: unknown, round: string): StaffEvent | null {
  const raw = objectValue(value);
  if (!raw) return null;
  const reference = readRef(raw.reference, round);
  if (!reference || reference.kind !== "event") return null;
  if (typeof raw.action !== "string") return historicalEventFrom(raw, reference, round);
  const id = reference.id;
  const targetRefs = readRefs(raw.target_refs, round);
  const targetRef = readRef(raw.target_ref, round);
  return {
    reference,
    id,
    time: stringValue(raw.time, "—"),
    action: stringValue(raw.action, "—"),
    target: stringValue(raw.target),
    targetRef,
    ...(targetRefs.length ? { targetRefs } : {}),
    actor: stringValue(raw.actor),
    actorMind: stringValue(raw.actor_mind),
    actorBody: stringValue(raw.actor_body),
    accountId: stringValue(raw.account_id),
    operator: stringValue(raw.operator),
    admin: raw.admin === true,
    result: stringValue(raw.result),
    reason: stringValue(raw.reason),
    before: stringValue(raw.before),
    after: stringValue(raw.after),
    includedThrough: stringValue(raw.included_through),
    caseId: stringValue(raw.case_id),
  };
}

/** Expand the server's full historical row without inventing a source event. */
function historicalEventFrom(raw: ObjectValue, reference: StaffRef, round: string): StaffEvent | null {
  if (typeof raw.event_type !== "string") return null;
  const payload = objectValue(raw.payload);
  const refs = readRefs(raw.refs, round);
  const occupantAccount = isProfileId(raw.occupant_account) ? { round: "", kind: "account", id: raw.occupant_account } satisfies StaffRef : null;
  const occupantMind = isDecimalId(raw.occupant_mind) ? { round: reference.round, kind: "mind", id: raw.occupant_mind } satisfies StaffRef : null;
  const body = readRef(raw.body, round) ?? refs.find((ref) => ref.kind === "body");
  const mind = readRef(raw.mind, round) ?? refs.find((ref) => ref.kind === "mind") ?? occupantMind;
  const account = readRef(raw.account, round) ?? refs.find((ref) => ref.kind === "account") ?? occupantAccount;
  const presentation = historicalEventPresentation(
    raw.event_type,
    payload,
    refs,
    (value) => readRef(value, round),
    raw.created_at_ms,
  );
  const adminOrigin = objectValue(raw.admin_origin);
  const adminProfileId = stringValue(adminOrigin?.profile, "");
  const action = stringValue(payload?.action, stringValue(payload?.event, raw.event_type));
  const sourceSeq = isDecimalId(stringValue(payload?.seq))
    ? stringValue(payload?.seq)
    : typeof payload?.seq === "number" && Number.isSafeInteger(payload.seq) && payload.seq >= 0
      ? String(payload.seq)
      : undefined;
  return {
    reference,
    id: reference.id,
    time: presentation.time,
    action,
    eventType: raw.event_type,
    ...(typeof raw.server_id === "string" ? { serverId: raw.server_id } : {}),
    ...(typeof raw.created_at_ms === "number" ? { createdAtMs: raw.created_at_ms } : {}),
    ...(sourceSeq ? { sourceSeq } : {}),
    ...(presentation.target === undefined ? {} : { target: presentation.target }),
    ...(presentation.targetRef ? { targetRef: presentation.targetRef } : {}),
    ...(body ? { actorBody: body.id } : {}),
    ...(mind ? { actorMind: mind.id } : {}),
    ...(body ? { bodyRef: body } : {}),
    ...(mind ? { mindRef: mind } : {}),
    ...(account ? { accountRef: account } : {}),
    ...(account ? { accountId: account.id } : {}),
    ...(typeof raw.actor === "string" ? { actor: raw.actor } : {}),
    ...(isProfileId(adminProfileId) ? { adminProfileId, operator: adminProfileId, admin: true } : raw.admin_origin !== undefined && raw.admin_origin !== null ? { admin: true } : {}),
    ...(typeof raw.controller === "string" ? { controller: raw.controller } : {}),
    ...(typeof raw.operation_id === "string" ? { operationId: raw.operation_id } : {}),
    ...(payload ? { payload } : {}),
    ...(refs.length ? { refs } : {}),
    ...(typeof raw.name === "string" ? { name: raw.name } : {}),
    ...(raw.deleted === true ? { deleted: true } : {}),
    ...(typeof payload?.result === "string" ? { result: payload.result } : {}),
    ...(typeof payload?.reason === "string" ? { reason: payload.reason } : {}),
    ...(typeof payload?.before === "string" ? { before: payload.before } : {}),
    ...(typeof payload?.after === "string" ? { after: payload.after } : {}),
    ...(typeof payload?.included_through === "string" ? { includedThrough: payload.included_through } : {}),
    ...(isDecimalId(payload?.case_id) ? { caseId: stringValue(payload?.case_id) } : {}),
  };
}

export function eventRows(session: StaffSession): StaffEvent[] {
  // The shell has already validated and normalized these HistoricalRows. Keep
  // their full identity metadata (including admin origin) intact.
  const rows = [...(session.events ?? []), ...(session.audit ?? [])]
    .filter((row): row is StaffEvent => !!row.reference && row.reference.kind === "event" && typeof row.action === "string");
  return [...new Map(rows.map((row) => [refKey(row.reference), row])).values()];
}

export function sameRef(left: StaffRef | undefined, right: StaffRef): boolean {
  return !!left && left.round === right.round && left.kind === right.kind && left.id === right.id;
}

export function eventMatchesRef(event: StaffEvent, ref: StaffRef, round: string): boolean {
  if (ref.kind === "event") return event.reference.round === ref.round && event.reference.id === ref.id;
  const targets = [event.targetRef, ...(event.targetRefs ?? [])]
    .map((item) => readRef(item, round)).filter((item): item is StaffRef => !!item);
  if (targets.some((target) => sameRef(target, ref))) return true;
  if (ref.kind === "account") return event.accountId === ref.id;
  if (ref.round !== event.reference.round) return false;
  if (ref.kind === "mind") return event.actorMind === ref.id;
  if (ref.kind === "body" || ref.kind === "entity") {
    return event.actorBody === ref.id || event.target === ref.id;
  }
  return false;
}

/**
 * Context pages follow opaque index cursors, so retain each loaded page by its exact
 * anchor. The native bridge keeps only the latest response; this cache lets a
 * case show all pages the operator has explicitly opened without deriving rows
 * from an anchor or collapsing rows from another anchor.
 */
interface SavedContext {
  rows: Map<string, StaffEvent>;
  fullRows: Map<string, ObjectValue>;
  profiles: Map<string, StaffProfile>;
  next: string | null;
  error: string | null;
  limit: number;
}

interface SavedCase {
  value: StaffCase;
  raw: ObjectValue;
  next: string | null;
  error: string | null;
  limit: number;
}

const contextCache = new Map<string, SavedContext>();
const caseCache = new Map<string, SavedCase>();
const responseProfiles = new Map<string, StaffProfile>();
const EMPTY_CASE_LIST: CaseListPage = { items: null, next: null, error: null, limit: DEFAULT_RECORD_LIMIT };
let caseListPage = EMPTY_CASE_LIST;
let cacheRound = "";
let rememberedResponseKey = "";

export function resetRecordCaches(): void {
  contextCache.clear();
  caseCache.clear();
  responseProfiles.clear();
  caseListPage = EMPTY_CASE_LIST;
  cacheRound = "";
  rememberedResponseKey = "";
}

function ensureCacheRound(round: string): void {
  if (cacheRound === round) return;
  resetRecordCaches();
  cacheRound = round;
}

function lruGet<K, V>(cache: Map<K, V>, key: K): V | undefined {
  const value = cache.get(key);
  if (value === undefined) return undefined;
  cache.delete(key);
  cache.set(key, value);
  return value;
}

function lruSet<K, V>(cache: Map<K, V>, key: K, value: V, capacity: number): void {
  cache.delete(key);
  cache.set(key, value);
  while (cache.size > capacity) {
    const oldest = cache.keys().next().value as K | undefined;
    if (oldest === undefined) break;
    cache.delete(oldest);
  }
}

function clearContext(entry: SavedContext): void {
  entry.rows.clear();
  entry.fullRows.clear();
  entry.profiles.clear();
  entry.next = null;
  entry.error = null;
  entry.limit = DEFAULT_RECORD_LIMIT;
}

function contextEntry(key: string): SavedContext {
  const existing = lruGet(contextCache, key);
  if (existing) return existing;
  const created: SavedContext = {
    rows: new Map(), fullRows: new Map(), profiles: new Map(), next: null, error: null, limit: DEFAULT_RECORD_LIMIT,
  };
  lruSet(contextCache, key, created, MAX_CONTEXT_ENTRIES);
  return created;
}

function queryPageLimit(query: ObjectValue): number {
  const raw = query.limit;
  return typeof raw === "number" && Number.isSafeInteger(raw) && raw > 0 && raw <= DEFAULT_RECORD_LIMIT
    ? raw
    : DEFAULT_RECORD_LIMIT;
}

function rememberCasePage(session: StaffSession, response: ObjectValue, query: ObjectValue): void {
  const target = readRef(query.case);
  if (target?.kind !== "case") return;
  const key = refKey(target);
  const previous = nextCursor(query.after) ? caseCache.get(key) : null;
  const result = objectValue(response.result);
  const raw = result?.kind === "case" ? objectValue(result.case) : null;
  const parsed = caseFromRaw(raw, session.roundId);
  if (response.error || !raw || !parsed || !sameRef(parsed.reference, target)) {
    if (previous) previous.error = responseError(response);
    else caseCache.delete(key);
    return;
  }
  const bounded = boundedRawCase(raw);
  const limit = queryPageLimit(query);
  lruSet(caseCache, key, {
    value: previous ? mergeCases(previous.value, parsed) : parsed,
    raw: previous ? mergeRawCases(previous.raw, bounded) : bounded,
    next: nextCursor(result?.next),
    error: null,
    limit: previous ? Math.min(previous.limit, limit) : limit,
  }, MAX_CASE_ENTRIES);
}

const CASE_HISTORY = ["notes", "statuses", "outcomes", "participant_actions"];
const CASE_LISTS = ["direct_anchor_history", "case_addressed_events", "attachments", ...CASE_HISTORY];

function boundedRawCase(raw: ObjectValue): ObjectValue {
  const bounded: ObjectValue = { ...raw };
  for (const key of CASE_LISTS) {
    const rows = raw[key];
    if (Array.isArray(rows)) bounded[key] = CASE_HISTORY.includes(key)
      ? rows.slice(-MAX_CASE_NESTED_ROWS) : rows.slice(0, MAX_CONTEXT_ROWS);
  }
  return bounded;
}

/** A durable request id belongs to its author. Keep later pages reachable
 * when the decision window fills, including an updated pending intent. */
function mergeDecisions<T>(left: T[], right: T[]): T[] {
  const rows = new Map<string, T>();
  for (const row of [...left, ...right]) {
    const entry = objectValue(row);
    if (entry && isProfileId(entry.author) && typeof entry.request_id === "string") {
      rows.set(`${entry.author}:${entry.request_id}`, row);
    }
  }
  return [...rows.values()].slice(-MAX_CASE_NESTED_ROWS);
}

/** Keep the latest distinct rows in page order. An opening read restores the beginning. */
function mergeRows<T>(left: T[], right: T[], keepFirst = false): T[] {
  const seen = new Set<string | undefined>();
  const rows: T[] = [];
  for (const row of [...left, ...right]) {
    const key = JSON.stringify(row);
    if (seen.has(key)) continue;
    seen.add(key);
    rows.push(row);
    if (keepFirst && rows.length === MAX_CASE_NESTED_ROWS) break;
  }
  return keepFirst ? rows : rows.slice(-MAX_CASE_NESTED_ROWS);
}

function mergeRawCases(left: ObjectValue, right: ObjectValue): ObjectValue {
  const merged: ObjectValue = { ...left, ...right };
  for (const key of CASE_LISTS) {
    const a = Array.isArray(left[key]) ? left[key] : [];
    const b = Array.isArray(right[key]) ? right[key] : [];
    if (a.length || b.length) merged[key] = key === "participant_actions"
      ? mergeDecisions(a, b) : mergeRows(a, b, key === "direct_anchor_history");
  }
  return merged;
}

function mergeCases(left: StaffCase, right: StaffCase): StaffCase {
  // Keep each new page reachable even after the local window fills.
  const refs = (a: StaffRef[], b: StaffRef[]) => uniqueRefs([...a, ...b]).slice(-MAX_CONTEXT_ROWS);
  const merged: StaffCase = {
    ...left,
    ...right,
    anchorHistory: refs(left.anchorHistory, right.anchorHistory),
    addressedEvents: refs(left.addressedEvents, right.addressedEvents),
    attachments: refs(left.attachments, right.attachments),
    notes: mergeRows(left.notes, right.notes),
    statuses: mergeRows(left.statuses, right.statuses),
    outcomes: mergeRows(left.outcomes, right.outcomes),
    participantActions: mergeDecisions(left.participantActions, right.participantActions),
  };
  const entityRefs = refs(left.entityRefs ?? [], right.entityRefs ?? []);
  const accountIds = [...new Set([...(left.accountIds ?? []), ...(right.accountIds ?? [])])].slice(-MAX_CONTEXT_ROWS);
  const mindIds = [...new Set([...(left.mindIds ?? []), ...(right.mindIds ?? [])])].slice(-MAX_CONTEXT_ROWS);
  const eventRefs = refs(left.eventRefs ?? [], right.eventRefs ?? []);
  if (entityRefs.length) merged.entityRefs = entityRefs;
  if (accountIds.length) merged.accountIds = accountIds;
  if (mindIds.length) merged.mindIds = mindIds;
  if (eventRefs.length) merged.eventRefs = eventRefs;
  return merged;
}

function forEachNormalizedProfile(values: unknown, visit: (profile: StaffProfile) => void): void {
  if (!Array.isArray(values)) return;
  for (let index = 0; index < values.length && index < MAX_CONTEXT_PROFILES; index += 1) {
    const raw = objectValue(values[index]);
    if (!raw) continue;
    const id = raw.id;
    if (!isProfileId(id)) continue;
    const username = raw.username;
    if (typeof username !== "string") continue;
    const rawAvatar = raw.avatar;
    if (typeof rawAvatar !== "string") continue;
    const role = raw.role;
    if (typeof role !== "string") continue;
    const avatar = rawAvatar === "portrait-01" || rawAvatar === "portrait-02" || rawAvatar === "portrait-03" || rawAvatar === "portrait-04" || rawAvatar === "unknown"
      ? rawAvatar
      : "unknown";
    visit({ id, username, avatar, role });
  }
}

function saveProfiles(entry: SavedContext, values: unknown): void {
  forEachNormalizedProfile(values, (profile) => lruSet(entry.profiles, profile.id, profile, MAX_CONTEXT_PROFILES));
}

/** Save every response row before another query replaces the bridge value. */
export function rememberRecordResponse(session: StaffSession): void {
  const response = recordResponse(session);
  if (!response) return;
  const responseKey = rememberedKey(response);
  if (responseKey === rememberedResponseKey) return;
  rememberedResponseKey = responseKey;
  const result = objectValue(response.result);
  const query = objectValue(response.query);
  if (query?.op === "cases") {
    const error = responseError(response);
    if (error) {
      caseListPage = { ...caseListPage, error, next: error === CURSOR_NOT_ISSUED ? null : caseListPage.next };
    } else if (result?.kind === "cases" && Array.isArray(result.items)) {
      const items = result.items.map((item) => caseFromRaw(item, session.roundId)).filter((item): item is StaffCase => !!item);
      const limit = queryPageLimit(query);
      caseListPage = {
        items,
        next: typeof result.next === "string" ? result.next : null,
        error: null,
        limit: nextCursor(query.after) ? Math.min(caseListPage.limit, limit) : limit,
      };
    }
    return;
  }
  if (query?.op === "case") {
    rememberCasePage(session, response, query);
    return;
  }
  if (!result) {
    const anchor = readRef(query?.anchor, session.roundId);
    if (query?.op === "context" && anchor) {
      const entry = contextEntry(refKey(anchor));
      const error = responseError(response);
      entry.error = error;
      if (error === CURSOR_NOT_ISSUED || !nextCursor(query?.after)) entry.next = null;
    }
    return;
  }
  if (result.kind !== "context") return;
  const anchor = readRef(query?.anchor, session.roundId) ?? readRef(objectValue(result.context)?.anchor, session.roundId);
  if (!anchor) return;
  const entry = contextEntry(refKey(anchor));
  const after = nextCursor(query?.after);
  if (!after) clearContext(entry);
  if (Array.isArray(result.rows)) {
    for (const value of result.rows) {
      const raw = objectValue(value);
      const event = eventFrom(value, session.roundId);
      if (!raw || !event) continue;
      const key = refKey(event.reference);
      lruSet(entry.rows, key, event, MAX_CONTEXT_ROWS);
      lruSet(entry.fullRows, key, raw, MAX_CONTEXT_ROWS);
    }
  }
  saveProfiles(entry, result.profiles);
  // Evict old rows, never the server's only route to the next page.
  entry.next = nextCursor(objectValue(result.context)?.next);
  entry.error = responseError(response);
  const limit = query ? queryPageLimit(query) : DEFAULT_RECORD_LIMIT;
  entry.limit = after ? Math.min(entry.limit, limit) : limit;
}

/** Looking at an unloaded subject must not evict a loaded one. */
function savedContext(session: StaffSession, anchor: StaffRef): SavedContext | undefined {
  if (typeof session.roundId === "string") rememberRecordResponse(session);
  return lruGet(contextCache, refKey(anchor));
}

export function contextRows(session: StaffSession, anchor: StaffRef): StaffEvent[] {
  const cached = savedContext(session, anchor);
  return cached ? [...cached.rows.values()] : [];
}

export function contextPageFor(session: StaffSession, anchor: StaffRef): ContextPage {
  const cached = savedContext(session, anchor);
  if (!cached) return { rows: [], fullRows: [], profiles: [], next: null, error: null, loading: false };
  return {
    rows: [...cached.rows.values()],
    fullRows: [...cached.fullRows.values()],
    profiles: [...cached.profiles.values()],
    next: cached.next,
    error: cached.error,
    loading: false,
  };
}

export function contextFullRows(session: StaffSession, anchor: StaffRef): ObjectValue[] {
  return contextPageFor(session, anchor).fullRows;
}

export function contextQueryAnchor(session: StaffSession): StaffRef | null {
  const response = recordResponse(session);
  const query = objectValue(response?.query);
  return readRef(query?.anchor, session.roundId);
}

/** The native bridge keeps one session-local durable response. */
export function recordResponse(session: StaffSession): ObjectValue | null {
  if (typeof session.roundId === "string") ensureCacheRound(session.roundId);
  const records = objectValue(session.records);
  const response = objectValue(records?.response);
  const op = objectValue(response?.query)?.op;
  if (response && (op === "case" || op === "cases" || op === "context")
    && (typeof response.request_id !== "string" || !response.request_id
      || !admitStaffReadResponse(session.roundId, op, response))) return null;
  return response;
}

export function responseCase(session: StaffSession, reference?: StaffRef | null): StaffCase | null {
  rememberRecordResponse(session);
  if (reference) return cachedCase(session, reference);
  const response = recordResponse(session);
  const result = objectValue(response?.result);
  const query = objectValue(response?.query);
  const target = readRef(query?.case);
  if (response?.error || query?.op !== "case" || result?.kind !== "case" || !target
    || !sameRef(readRef(objectValue(result.case)?.reference) ?? undefined, target)) return null;
  return cachedCase(session, target);
}

export function cachedCase(session: StaffSession, reference: StaffRef): StaffCase | null {
  if (typeof session.roundId === "string") ensureCacheRound(session.roundId);
  return lruGet(caseCache, refKey(reference))?.value ?? null;
}

/** Keep one page of summaries while detail and context reads replace the response slot. */
export function caseListFor(session: StaffSession): CaseListPage {
  rememberRecordResponse(session);
  return caseListPage;
}

export function casePageFor(session: StaffSession, reference: StaffRef): RecordPage {
  rememberRecordResponse(session);
  const saved = lruGet(caseCache, refKey(reference));
  if (!saved) {
    const response = recordResponse(session);
    const query = objectValue(response?.query);
    const queried = readRef(query?.case, session.roundId);
    return queried && sameRef(queried, reference)
      ? { items: [], next: null, error: responseError(response), loading: false }
      : { items: [], next: null, error: null, loading: false };
  }
  return { items: [saved.raw], next: saved.next, error: saved.error, loading: false };
}

function admitResponseProfiles(session: StaffSession, writes?: StaffProfile[]): void {
  const response = recordResponse(session);
  const result = response?.error ? null : objectValue(response?.result);
  let context: SavedContext | null = null;
  let values: unknown;
  if (result?.kind === "context") {
    const query = objectValue(response?.query);
    const anchor = readRef(query?.anchor, session.roundId) ?? readRef(objectValue(result.context)?.anchor, session.roundId);
    if (anchor) context = contextEntry(refKey(anchor));
    values = result.profiles;
  } else if (result?.kind === "profile") {
    values = [objectValue(objectValue(result.profile)?.identity)];
  } else {
    return;
  }
  forEachNormalizedProfile(values, (profile) => {
    if (context) lruSet(context.profiles, profile.id, { ...profile }, MAX_CONTEXT_PROFILES);
    lruSet(responseProfiles, `${session.roundId}:${profile.id}`, profile, MAX_CONTEXT_PROFILES);
    writes?.push(profile);
  });
}

function cachedResponseProfile(session: StaffSession, id: string): StaffProfile | null {
  const responseProfile = lruGet(responseProfiles, `${session.roundId}:${id}`);
  if (responseProfile) return responseProfile;
  for (const entry of contextCache.values()) {
    const profile = entry.profiles.get(id);
    if (profile) return profile;
  }
  return null;
}

/** Resolve only profile metadata included by the authoritative record result. */
export function responseProfileFor(session: StaffSession, id: string): StaffProfile | null {
  admitResponseProfiles(session);
  return cachedResponseProfile(session, id);
}

/** Batch adjacent read-only timeline lookups. The render must not change the session or record caches. */
export function withResponseProfileBatch<T>(
  session: StaffSession,
  render: (profileFor: (id: string) => StaffProfile | null) => T,
): T {
  const writes: StaffProfile[] = [];
  let lastId: string | null = null;
  let repeated = false;
  const profileFor = (id: string): StaffProfile | null => {
    if (lastId === null) admitResponseProfiles(session, writes);
    else repeated = true;
    lastId = id;
    return cachedResponseProfile(session, id);
  };
  try {
    return render(profileFor);
  } finally {
    // A page fits the LRU. After its first admission, hits reorder but never evict.
    // Restore the page prefix's write order, then the final hit, as in per-row admission.
    if (repeated && writes.length) {
      for (const profile of writes) {
        lruSet(responseProfiles, `${session.roundId}:${profile.id}`, profile, MAX_CONTEXT_PROFILES);
      }
      lruGet(responseProfiles, `${session.roundId}:${lastId}`);
    }
  }
}

/** The engine's refusal of a page cursor it did not issue to this session for this query. */
export const CURSOR_NOT_ISSUED = "staff.cursor_not_issued";
/** The engine's refusal when one query reply exceeds the 256 KiB bridge cap. */
export const RESPONSE_TOO_LARGE = "staff.response_too_large";

/** Halve a query's page limit after an oversized reply, stopping at 1. */
export function smallerPageQuery(query: ObjectValue): ObjectValue | null {
  const rawLimit = query.limit;
  const limit = typeof rawLimit === "number" && Number.isSafeInteger(rawLimit) && rawLimit > 0
    ? rawLimit
    : rawLimit === undefined ? DEFAULT_RECORD_LIMIT : null;
  if (limit === null || limit <= 1) return null;
  return { ...query, limit: Math.floor(limit / 2) };
}

export function casePageLimit(session: StaffSession, reference: StaffRef | null): number {
  if (typeof session.roundId === "string") ensureCacheRound(session.roundId);
  if (!reference || reference.kind !== "case") return DEFAULT_RECORD_LIMIT;
  return caseCache.get(refKey(reference))?.limit ?? DEFAULT_RECORD_LIMIT;
}

export function contextPageLimit(session: StaffSession, anchor: StaffRef | null): number {
  if (typeof session.roundId === "string") ensureCacheRound(session.roundId);
  if (!anchor) return DEFAULT_RECORD_LIMIT;
  return contextCache.get(refKey(anchor))?.limit ?? DEFAULT_RECORD_LIMIT;
}

let reopenedResponseKey = "";

/**
 * Page cursors die with the session and the round, so a refused "load more"
 * reopens its query from the first page (engine docs/staff/history.md), once
 * per response envelope; an opening page is never refused this way.
 */
export function cursorReopenQuery(session: StaffSession): Record<string, Json> | null {
  const response = recordResponse(session);
  if (!response || stringValue(response.error) !== CURSOR_NOT_ISSUED) return null;
  const query = objectValue(response.query);
  if (!query || nextCursor(query.after) === null) return null;
  const key = rememberedKey(response);
  if (key === reopenedResponseKey) return null;
  reopenedResponseKey = key;
  const { after: _after, ...opening } = query;
  return { kind: "query", query: JSON.stringify(opening) };
}

function nextCursor(value: unknown): string | null {
  if (typeof value === "string" || typeof value === "number") return String(value);
  return null;
}

function rememberedKey(response: ObjectValue): string {
  const requestId = stringValue(response.request_id);
  const query = canonical(response.query);
  const error = stringValue(response.error);
  return `${requestId}\u0000${query}\u0000${error}`.slice(0, 4096);
}

export function pageFor(session: StaffSession, kind: "case" | "profile" | "context"): RecordPage {
  rememberRecordResponse(session);
  const response = recordResponse(session);
  const result = objectValue(response?.result);
  if (!response || !result || stringValue(result.kind) !== kind) {
    return { items: [], next: null, error: responseError(response), loading: false };
  }
  const payload = objectValue(result[kind]);
  return {
    items: payload ? [payload] : [],
    next: nextCursor(payload?.next),
    error: responseError(response),
    loading: false,
  };
}

function responseError(response: ObjectValue | null): string | null {
  return stringValue(response?.error, "") || null;
}

export function pageEvents(session: StaffSession, kind: "case" | "context"): StaffEvent[] {
  return pageFor(session, kind).items
    .map((item) => eventFrom(item, session.roundId))
    .filter((item): item is StaffEvent => !!item);
}

/** Deduplicate the exact anchor union and explicit case events before sorting once. */
export function allCaseEvents(session: StaffSession, item: StaffCase): StaffEvent[] {
  rememberRecordResponse(session);
  const addressed = new Set(caseEventRefs(session, item).map(refKey));
  const rows = new Map<string, StaffEvent>();
  for (const event of eventRows(session)) {
    const key = refKey(event.reference);
    if (event.caseId === item.id || addressed.has(key)) rows.set(key, event);
  }
  for (const anchor of caseAnchorRefs(session, item)) {
    const context = lruGet(contextCache, refKey(anchor));
    if (context) for (const [key, event] of context.rows) rows.set(key, event);
  }
  return [...rows.values()]
    .sort((left, right) => left.time.localeCompare(right.time) || compareEventOrder(left, right));
}

export function queryJson(op: string, body: ObjectValue): string {
  return JSON.stringify({ op, ...body });
}

export function casesQuery(after?: string | null): Record<string, Json> {
  return {
    kind: "query",
    query: JSON.stringify({ op: "cases", ...(after ? { after } : {}), limit: caseListPage.limit }),
  };
}

export function caseQuery(session: StaffSession, item: StaffCase, after?: string | null): Record<string, Json> {
  const ref = caseRef(session, item);
  return {
    kind: "query",
    query: JSON.stringify({ op: "case", case: ref, ...(after ? { after } : {}), limit: casePageLimit(session, ref) }),
  };
}

export function contextQuery(session: StaffSession, anchor: StaffRef, after?: string | null): Record<string, Json> {
  return {
    kind: "query",
    query: JSON.stringify({ op: "context", anchor, ...(after ? { after } : {}), limit: contextPageLimit(session, anchor) }),
  };
}

export function profileQuery(account: StaffRef, after?: string | null): Record<string, Json> {
  return {
    kind: "query",
    query: JSON.stringify({ op: "profile", target: account, ...(after ? { after } : {}), limit: 64 }),
  };
}

export function conversationQuery(conversation: StaffRef, after?: string | null): Record<string, Json> {
  return {
    kind: "query",
    query: JSON.stringify({ op: "conversation", conversation, ...(after ? { after } : {}), limit: 16, newest: true }),
  };
}

export function entitiesForRef(session: StaffSession, ref: StaffRef): StaffEntity[] {
  const selected = selectedLiveBody(session, ref);
  const candidates = [...(session.entities ?? [])];
  if (selected && !candidates.some((entity) => exactRef(entity.ref, selected.ref, session.roundId))) candidates.push(selected);
  const matches = candidates.filter((entity) => {
    const related = (entity.refs ?? []).some((candidate) => exactRef(candidate, ref, session.roundId));
    if (related || exactRef(entity.ref, ref, session.roundId)) return true;
    if (ref.kind === "account") return ref.round === "" && entity.accountId === ref.id;
    if (ref.round !== session.roundId) return false;
    if (ref.kind === "mind") return entity.mindId === ref.id;
    if (ref.kind === "body") return entity.bodyId === ref.id;
    return false;
  });
  return [...new Map(matches.map((entity) => [`${entity.ref.round}:${entity.ref.kind}:${entity.ref.id}`, entity])).values()];
}

function exactRef(candidate: StaffRef, ref: StaffRef, round: string): boolean {
  if (candidate.kind !== ref.kind || candidate.id !== ref.id) return false;
  if (candidate.kind === "account") return candidate.round === "" && ref.round === "";
  return candidate.round === round && ref.round === round;
}

function selectedLiveBody(session: StaffSession, ref: StaffRef): StaffEntity | null {
  if (ref.kind !== "account" || ref.round !== "") return null;
  const inspection = session.inspector;
  if (!inspection || !inspection.found || inspection.tombstone
    || inspection.target.round !== session.roundId
    || !LIVE_BODY_KINDS.has(inspection.target.kind)) return null;
  const payload = objectValue(inspection.payload);
  if (!payload || payload.live !== true || payload.entity_id !== undefined && String(payload.entity_id) !== inspection.target.id) return null;
  if (!isProfileId(payload.account_id) || payload.account_id !== ref.id) return null;
  const kind = typeof payload.kind === "string" && LIVE_BODY_KINDS.has(payload.kind) ? payload.kind : inspection.target.kind;
  const position = objectValue(payload.position);
  const pos = position && typeof position.x === "number" && Number.isFinite(position.x)
    && typeof position.y === "number" && Number.isFinite(position.y)
    ? { x: position.x, y: position.y, ...(typeof position.z === "number" && Number.isFinite(position.z) ? { z: position.z } : {}) }
    : undefined;
  const mindId = payload.mind_id === undefined || payload.mind_id === null ? undefined : isDecimalId(payload.mind_id) ? payload.mind_id : null;
  const bodyId = payload.body_id === undefined || payload.body_id === null ? undefined : isDecimalId(payload.body_id) ? payload.body_id : null;
  if (mindId === null || bodyId === null) return null;
  return {
    id: inspection.target.id,
    ref: inspection.target,
    kind,
    name: typeof payload.name === "string" && payload.name ? payload.name : `${kind} · ${inspection.target.id}`,
    accountId: payload.account_id,
    ...(mindId ? { mindId } : {}),
    ...(bodyId ? { bodyId } : {}),
    ...(pos ? { pos } : {}),
    live: true,
  };
}

const LIVE_BODY_KINDS = new Set(["entity", "player", "body", "mob"]);
