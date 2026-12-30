import { readRef, refKey } from "../model";

type ObjectValue = Record<string, unknown>;
export type StaffReadKind = "profile" | "conversation" | "economy" | "case" | "cases" | "context";

/** Keep the latest read for each exact target in the current round. */
export const MAX_READ_INTENTS = 128;

interface ReadIntent {
  requestId: string;
  queryKey: string;
}

let intentRound = "";
const intents = new Map<string, ReadIntent>();

export function resetReadIntents(): void {
  intents.clear();
  intentRound = "";
}

/** Register before a query action is returned to the native bridge. */
export function rememberStaffRead(round: string, requestId: string, action: unknown): void {
  const query = queryFromAction(action);
  if (!query) return;
  const kind = query.op;
  if (kind !== "profile" && kind !== "conversation" && kind !== "case" && kind !== "cases"
      && kind !== "context" && kind !== "economy") return;
  const identity = readIdentity(kind, query);
  if (!identity) return;
  ensureRound(round);
  const key = `${kind}\u0000${identity}`;
  intents.delete(key);
  intents.set(key, { requestId, queryKey: canonical(query) });
  while (intents.size > MAX_READ_INTENTS) {
    const oldest = intents.keys().next().value;
    if (oldest === undefined) break;
    intents.delete(oldest);
  }
}

/** Admit only the newest exact request/query once local intent exists. */
export function admitStaffReadResponse(round: string, kind: StaffReadKind, response: unknown): boolean {
  ensureRound(round);
  const raw = objectValue(response);
  const query = objectValue(raw?.query);
  if (!raw || !query || query.op !== kind) return false;
  const identity = readIdentity(kind, query);
  if (!identity) return false;
  const intent = intents.get(`${kind}\u0000${identity}`);
  // A reconnect or fixture may carry an authorized response from before this
  // page issued a local read. Preserve that initial ambient snapshot.
  if (!intent) return true;
  return typeof raw.request_id === "string"
    && raw.request_id === intent.requestId
    && canonical(query) === intent.queryKey;
}

function ensureRound(round: string): void {
  if (intentRound === round) return;
  intents.clear();
  intentRound = round;
}

function queryFromAction(action: unknown): ObjectValue | null {
  const raw = objectValue(action);
  if (raw?.kind !== "query" || typeof raw.query !== "string") return null;
  try {
    return objectValue(JSON.parse(raw.query));
  } catch {
    return null;
  }
}

function readIdentity(kind: StaffReadKind, query: ObjectValue): string | null {
  // Every cursor moves the same directory. A late page must not undo a restart.
  if (kind === "cases") return "directory";
  if (kind === "context") return refKey(readRef(query.anchor)) || null;
  if (kind === "economy") return typeof query.source_db === "string" && query.selector && typeof query.selector === "object"
    ? `${query.source_db}\u0000${canonical(query.selector)}`
    : null;
  const reference = readRef(kind === "profile" ? query.target : query[kind]);
  if (!reference || reference.kind !== (kind === "profile" ? "account" : kind)) return null;
  return refKey(reference);
}

function objectValue(value: unknown): ObjectValue | null {
  return value && typeof value === "object" && !Array.isArray(value) ? value as ObjectValue : null;
}

export function canonical(value: unknown): string {
  if (Array.isArray(value)) return `[${value.map(canonical).join(",")}]`;
  if (value && typeof value === "object") {
    return `{${Object.keys(value as ObjectValue).sort().map((key) => `${JSON.stringify(key)}:${canonical((value as ObjectValue)[key])}`).join(",")}}`;
  }
  return JSON.stringify(value) ?? "null";
}
