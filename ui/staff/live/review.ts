import type { UiNode } from "@lunatic/ui";
import { Dialog, t } from "@lunatic/ui";
import { freezeReference, localButton, packActionRequest, staffRequest } from "../shared/actions";
import type { StaffEntity, StaffPackAction, StaffSession } from "../model";
import { entityFor, refKey } from "../model";
import { press, text } from "../../view";
import * as S from "../strings";
import { liveState } from "./state";

let reviewed: StaffEntity | null = null;

/** Save the displayed row so a later selection cannot retarget its review. */
export function rememberReviewTarget(session: StaffSession, entity: StaffEntity): void {
  reviewed = { ...entity, ref: freezeReference(entity.ref) };
}

export function reviewTarget(session: StaffSession): StaffEntity | null {
  const state = liveState(session);
  if (!state.review) return null;
  return reviewed && refKey(reviewed.ref) === refKey(state.review.target)
    ? reviewed
    : entityFor(session, state.review.target.id);
}

export function reviewDialog(session: StaffSession, target: StaffEntity): UiNode | null {
  const state = liveState(session);
  const pending = state.review;
  if (!pending || refKey(pending.target) !== refKey(target.ref)) return null;
  const declared = pending.verb === "pack" ? packAction(session, pending.action) : null;
  if (pending.verb === "pack" && !declared) return null;
  const title = declared ? S.REVIEW_PACK(t(declared.label_key)) : pending.verb === "gib" ? S.REVIEW_GIB : S.REVIEW_DELETE;
  const effect = declared ? (declared.description_key ? t(declared.description_key) : "") : pending.verb === "gib" ? S.GIB_EFFECT : S.DELETE_EFFECT;
  return Dialog("staff/review", {
    title,
    body: [
      text("staff/review/target", S.EXACT_TARGET(target.name, target.id), ["staff-review-target"]),
      text("staff/review/effect", effect, ["staff-muted"]),
    ],
    actions: [
      localButton("staff/review/cancel", S.KEEP_TARGET, () => { state.review = null; }, { variant: "ghost" }),
      press("staff/review/confirm", S.CONFIRM, () => {
        state.review = null;
        if (declared) return packActionRequest(session, declared.id, pending.target.id);
        return staffRequest(session, { kind: "edit", edit: { kind: pending.verb, target: pending.target.id } });
      }, { variant: "danger" }),
    ],
  }, { dismissEvent: "staff/review/cancel", dismissLabel: S.KEEP_TARGET, initialFocus: "staff/review/cancel" });
}

/** The readout's declaration of one pack action, if this principal may run it. */
export function packAction(session: StaffSession, id: string | undefined): StaffPackAction | null {
  return (session.staff_actions ?? []).find((action) => action.id === id) ?? null;
}

/** The last pack action's answer: done, declined, the pack's refusal, or the engine's key. */
export function packReplyText(session: StaffSession): string | null {
  const pending = liveState(session).packReply;
  const reply = session.records?.response;
  if (!pending || !reply || reply.request_id !== pending.requestId) return null;
  if (typeof reply.error === "string" && reply.error) return S.PACK_REFUSED(reply.error);
  const result = reply.result;
  if (!result) return null;
  if (result.ok === true) return S.PACK_DONE;
  if (typeof result.refused === "string") return S.PACK_REFUSED(t(result.refused));
  return S.PACK_DECLINED;
}
