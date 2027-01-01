import type { StaffSession } from "./model";
import { tfs } from "../strings";
import { knownRoundRefusalText } from "./round";
import * as S from "./strings";

/** Keep case decisions out of the round operator's refusal vocabulary. */
export function participantError(error: string | null): string {
  switch (error) {
    case "staff.owner_protected": return tfs("ui.staff.participant.protected");
    case "staff.stale_session": return tfs("ui.staff.participant.replaced");
    case "staff.stale_revision":
    case "staff.stale_round": return tfs("ui.staff.participant.stale");
    case "staff.forbidden":
    case "staff.not_authorized":
    case "staff.inactive": return tfs("ui.staff.participant.denied");
    case "staff.world_hold_active": return tfs("ui.staff.participant.hold");
    case "staff.storage_failed": return S.STORAGE_FAILED;
    default: return error ? S.REQUEST_FAILED(error) : tfs("ui.staff.participant.unknown");
  }
}

/** Staff request refusals and storage failures surfaced in the banner. */
export function staffNotice(session: Pick<StaffSession, "records" | "error">): { message: string; tone: string } | null {
  const response = session.records?.response;
  // Participant receipts are displayed only against the matching case and request.
  const query = response?.query;
  const participant = query && typeof query === "object" && "Participant" in query;
  const error = participant ? session.error : response?.error ?? session.error;
  if (error === "staff.stale_session" || error === "staff.owner_protected") {
    return { message: participantError(error), tone: "staff-warning" };
  }
  if (error === "staff.history_not_recorded") return { message: S.HISTORY_NOT_RECORDED, tone: "staff-warning" };
  if (error === "staff.storage_failed") return { message: S.STORAGE_FAILED, tone: "staff-warning" };
  const keyed = typeof error === "string" ? knownRoundRefusalText(error) : null;
  if (keyed) return { message: keyed, tone: "staff-warning" };
  if (error) return { message: S.REQUEST_FAILED(error), tone: "staff-warning" };
  return null;
}
