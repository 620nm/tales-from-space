// What is drawn over the station itself: the bar under a job this body
// is working, and what whoever spoke is saying. Both follow a disclosed
// entity through `anchor`; neither ever learns a coordinate.
//
// Speech is lettering, not a panel: tgstation's runechat, whose look is
// `interface/skin.dmf:79` (`.maptext`) and whose life is
// `code/datums/chatmessage.dm:1-18`. Sizes and colors live in
// `theme.ts`; voice color and per-speaker stacking live in `voice.ts`.
import type { UiNode } from "@lunatic/ui";
import { Stack } from "@lunatic/ui";
import type { GameplayView } from "./model";
import { MAIN_HUD_SCOPE, id as scopeId, type HudScope } from "./hud-scope";
import { speechOverlays } from "./voice";

const bounded = (ms: number): number => Math.max(1, Math.min(3600000, ms));

export function worldOverlays(view: GameplayView, scope: HudScope = MAIN_HUD_SCOPE): UiNode[] {
  const out: UiNode[] = [];
  const state = view.state;
  if (scope.inViewport) {
    if (state.progress?.length) {
      out.push(
        Stack(
          scopeId(scope, "progress-strip"),
          state.progress.map((job) => ({
            id: scopeId(scope, `progress/${job.job}/${job.sequence}`),
            type: "progress" as const,
            value: "0",
            class: ["gauge", "remote-progress-gauge"],
            duration: bounded(job.ms),
            expires: bounded(job.ms),
          })),
          {
            dir: "column",
            gap: 3,
            align: "center",
            cls: ["hudgroup", "remote-progress-strip"],
            style: { position: "absolute", left: "35%", right: "35%", top: 10 },
          },
        ),
      );
    }
    out.push(...speechOverlays(state.speech, scope));
    return out;
  }
  if (state.identity?.you != null && state.progress?.length)
    out.push({
      ...Stack(
        scopeId(scope, "progress"),
        state.progress.map((job) => ({
          id: scopeId(scope, `progress/${job.job}/${job.sequence}`),
          type: "progress" as const,
          value: "0",
          class: ["gauge"],
          duration: bounded(job.ms),
          expires: bounded(job.ms),
        })),
        { dir: "column", gap: 2, style: { width: 120 } },
      ),
      anchor: String(state.identity.you),
    });
  out.push(...speechOverlays(state.speech, scope));
  return out;
}
