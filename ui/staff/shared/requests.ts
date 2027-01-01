import type { ClientReport, Json } from "@lunatic/ui";
import { objectValue } from "../cases/records";
import type { StaffSession } from "../model";

// The host can coalesce several replies into one view. Only the latest dispatch
// can hold records.response. Settings and participant decisions own their receipts.
let outstanding: string | null = null;
let observedWait: string | null = null;
let scope = "";
let refusal = 0;

export function hostFailure(client: ClientReport | null): number {
  if (!client) return 0;
  for (let index = client.lines.length - 1; index >= 0; index--) {
    const line = client.lines[index];
    if (line?.kind === "refused" && line.key === "engine.client.pack.action_not_sent") return line.seq;
  }
  return 0;
}

export function staffReadBusy(): boolean {
  return outstanding !== null;
}

/** A native inspection can publish over a pending guest response. Only the
 * operator can retire that wait, and only after a view without its receipt. */
export function waitingForStaffReply(): string | null {
  return outstanding === observedWait ? outstanding : null;
}

export function releaseStaffWait(requestId: string): boolean {
  if (requestId !== waitingForStaffReply()) return false;
  outstanding = observedWait = null;
  return true;
}

/** Track only dispatched commands, including follow-up reads from onView. */
export function staffDispatch(action?: Json): { action?: Json } {
  const command = objectValue(action);
  const request = objectValue(command?.request);
  const body = objectValue(request?.action);
  if (scope && command?.kind === "staff" && typeof request?.request_id === "string" && body
      && !("Exit" in body || "Participant" in body || "Settings" in body || "Setting" in body))
    outstanding = request.request_id;
  return { action };
}

/** Share authority changes and new host refusals with the case response chain. */
export function observeStaffResponse(session: StaffSession | null, client: ClientReport | null) {
  const base = session?.allowed && session.operator
    ? `${session.roundId}/${session.operator.id}/${session.active}` : "";
  // An error-only view omits participant_control; keep the prior control scope
  // until an explicit payload arrives so recovery preserves page limits and outstanding ids.
  const keepControl = !!session?.error && session.participant_control === undefined
    && !!base && scope.startsWith(`${base}/`);
  const next = base ? (keepControl ? scope : `${base}/${session.participantControl}`) : "";
  const changed = next !== scope;
  const retireSession = changed && !!scope;
  const failure = hostFailure(client);
  const hostRefused = !changed && failure > refusal;
  // Pre-intent refusals can carry no request id. They never count as success.
  if (changed || session?.error || hostRefused) outstanding = null;
  scope = next;
  if (changed || hostRefused) refusal = failure;
  const latestRequestId = outstanding;
  const latestSettled = !!outstanding && session?.records?.response?.request_id === outstanding;
  if (latestSettled) outstanding = null;
  observedWait = outstanding;
  return { retireSession, hostRefused, latestRequestId, latestSettled };
}
