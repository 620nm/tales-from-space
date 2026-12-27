// The winch is hand-driven. Only the siphon needs power.
import type { UiNode, ViewportMark } from "@lunatic/ui";
import { Card, LabeledList, Stack, Viewport } from "@lunatic/ui";
import type { DocumentIdentity, IntakeState } from "../document-model";
import { documentAction, scriptAction } from "../document-action";
import { press, text } from "../view";
import * as S from "../strings";
import { teal } from "../theme/tokens";
import { sonarImage } from "./intake-sonar";

/** The tile camera counts from the center of the head, in tiles. */
function footprint(service: number): ViewportMark[] {
  const marks: ViewportMark[] = [];
  for (let y = -1; y <= 1; y++) {
    for (let x = -1; x <= 1; x++) {
      if (service === 1 && (x || y)) continue;
      if (service === 5 && x && y) continue;
      const tile = { x: x - 0.5, y: y - 0.5, width: 1, height: 1, color: teal };
      marks.push({ ...tile, fill: true, opacity: 0.14 }, { ...tile, opacity: 0.85 });
    }
  }
  return marks;
}

function picture(id: string, state: IntakeState): UiNode {
  const style = { width: 264, height: 264 };
  if (state.camera) {
    return Viewport({
      id: `${id}/camera`,
      camera: state.camera,
      fit: true,
      marks: footprint(state.service),
      label: S.tfs("ui.intake.camera"),
      style,
    });
  }
  if (state.sonar?.length === 121) {
    return sonarImage(`${id}/sonar`, state.sonar, state.service);
  }
  return Card(`${id}/offline`, [
    text(`${id}/signal`, S.tfs("ui.intake.no_signal"), ["doc-heading-meta"]),
  ], { cls: ["centered"], style });
}

function winchStatus(state: IntakeState): string {
  if (state.on) return S.tfs("ui.intake.locked");
  if (state.reason === "stalled") return S.tfs("ui.intake.stalled");
  if (state.travel !== "idle") {
    return S.tfs(state.automatic ? "ui.intake.continuous" : "ui.intake.stepping");
  }
  if (state.reason) return S.tfs(`ui.intake.${state.reason}`);
  return S.tfs(state.depth === 0 ? "ui.intake.deploy_hint" : "ui.intake.ready");
}

export function intakeBody(
  id: string,
  doc: DocumentIdentity,
  state: IntakeState,
  active: boolean,
): UiNode[] {
  const raised = state.depth === 0;
  const moving = state.travel !== "idle";
  const free = !moving && !state.on;
  active = active && state.reason !== "open";
  const canStart = state.powered && !raised && !moving;
  const mode = state.camera ? "camera" : state.sonar?.length === 121 ? "sonar" : "offline";
  const travel = moving ? state.travel : raised ? "raised" : "idle";
  const pump = state.blocked ? "blocked" : state.on ? "running" : "off";
  const readings = LabeledList(`${id}/readings`, [
    { label: S.tfs("ui.intake.depth"), value: S.tfs("ui.intake.depth_value", {
      meters: state.depth_m.toFixed(1), level: state.level,
    }) },
    { label: S.tfs("ui.intake.winch"), value: S.tfs(`ui.intake.${travel}`), tone: moving ? "on" : "idle" },
    { label: S.tfs("ui.intake.power"), value: S.tfs(state.powered ? "ui.intake.live" : "ui.intake.dead"),
      tone: state.powered ? "on" : "off" },
    { label: S.tfs("ui.intake.pump"), value: S.tfs(`ui.intake.${pump}`),
      tone: state.blocked ? "off" : state.on ? "on" : "idle" },
    { label: S.tfs("ui.intake.flow"), value: S.tfs("ui.intake.flow_value", { rate: state.rate_lps.toFixed(2) }) },
    { label: S.tfs("ui.intake.line"), value: state.line_kpa === undefined ? S.NO_READING
      : S.tfs("ui.intake.line_value", { pressure: state.line_kpa.toFixed(1) }) },
  ]);
  const service = Stack(`${id}/service`, [
    text(`${id}/area`, S.tfs("ui.intake.area"), ["list-label", "grow"]),
    ...[1, 5, 9].map((n) => press(`${id}/service/${n}`, String(n), scriptAction(doc, "service", String(n)), {
      label: S.tfs(`ui.intake.area_${n}`),
      variant: state.service === n ? "selected" : "default",
      disabled: !active,
      style: { width: 40 },
    })),
  ], { gap: 4, align: "center" });
  const motor = state.on ? "shutdown" : "start";
  const controls = Stack(`${id}/controls`, [
    text(`${id}/mode`, S.tfs(`ui.intake.${mode}`), ["section-title"]),
    readings,
    service,
    press(`${id}/act/${motor}`, S.tfs(`ui.intake.${motor}`),
      documentAction(doc, motor, {}), {
        variant: state.on ? "selected" : "primary",
        disabled: !active || (!state.on && !canStart),
      }),
  ], { dir: "column", gap: 6, cls: ["grow"] });
  const winch = (act: string, caption: string, enabled: boolean): UiNode =>
    press(`${id}/act/${act}`, S.tfs(`ui.intake.${caption}`), documentAction(doc, act, {}), {
      disabled: !active || !enabled,
      variant: act === "stop" && enabled ? "danger" : "default",
      cls: ["grow"],
    });
  return [
    Stack(`${id}/instrument`, [picture(id, state), controls], { gap: 12 }),
    text(`${id}/guidance`, winchStatus(state), ["notice"]),
    Stack(`${id}/winch`, [
      winch("lower", raised ? "deploy" : "lower", free && state.can_lower),
      winch("bottom", "bottom", free && state.can_lower),
      winch("stop", state.reason === "stalled" ? "retry" : "stop",
        moving && (state.automatic || state.reason === "stalled")),
      winch("raise", "raise", free && state.can_raise),
      winch("stow", "stow", free && state.can_raise),
    ], { gap: 4 }),
  ];
}
