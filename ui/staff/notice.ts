import type { StaffSession } from "./model";
import { knownRoundRefusalText } from "./round";
import * as S from "./strings";

/** Staff request refusals and storage failures surfaced in the banner. */
export function staffNotice(session: Pick<StaffSession, "records" | "error">): { message: string; tone: string } | null {
  const response = session.records?.response;
  const error = response?.error ?? session.error;
  if (error === "staff.history_not_recorded") return { message: S.HISTORY_NOT_RECORDED, tone: "staff-warning" };
  if (error === "staff.storage_failed") return { message: S.STORAGE_FAILED, tone: "staff-warning" };
  const keyed = typeof error === "string" ? knownRoundRefusalText(error) : null;
  if (keyed) return { message: keyed, tone: "staff-warning" };
  if (error) return { message: S.REQUEST_FAILED(error), tone: "staff-warning" };
  return null;
}
