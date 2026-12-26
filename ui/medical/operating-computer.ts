// The operating computer window (content/fixtures/operating_computer.luau):
// renders lying bodies streamed by the engine's generic nearby-entities feed
// (`live.nearby`), their part flags and blood readings, the next surgical
// steps each open or aimed part admits, and the viewer's aimed zone selector.
import type { ListRow, UiNode } from "@lunatic/ui";
import { LabeledList, Section } from "@lunatic/ui";
import type {
  DocumentIdentity,
  LiveProperty,
  NearbyEntity,
  NearbyPart,
  NearbyWorn,
  OperatingComputerOp,
  OperatingComputerState,
} from "../document-model";
import { scriptAction } from "../document-action";
import { press, row, text } from "../view";
import * as S from "../strings";

type Live = Record<string, LiveProperty>;

// Blood molar volume in this pack: 5.6 L / 14 mol = 0.4 L/mol = 400 mL/mol.
const ML_PER_MOLE = 400;

function isPartCovered(
  worn: NearbyWorn[],
  covers: Record<string, string[]> | undefined,
  zone: string,
): boolean {
  if (!covers) return false;
  return worn.some((item) => covers[item.proto]?.includes(zone) === true);
}

function nextStepsForPart(
  ops: OperatingComputerOp[],
  covers: Record<string, string[]> | undefined,
  entity: NearbyEntity,
  part: NearbyPart,
): ListRow[] {
  const body = entity.body;
  if (!body) return [];
  const covered = isPartCovered(body.worn ?? [], covers, part.zone);
  const flags = part.flags ?? [];
  const tags = part.tags ?? [];
  const sockets = part.sockets ?? [];
  const readouts = body.readouts ?? [];
  const out: ListRow[] = [];

  for (const op of ops) {
    if (op.missing_part) {
      if (part.present) continue;
    } else if (!part.present) {
      continue;
    }
    if (op.target_zone && part.zone !== op.target_zone) continue;
    if (op.non_chest && part.zone === "chest") continue;
    if (op.requires_head_bone_sawed && part.zone === "head" && !flags.includes("bone_sawed")) continue;
    if (op.needs_damage && !readouts.some((r) => r.id === op.needs_damage && r.value > 0)) continue;
    if (op.self_only && !entity.self) continue;
    if (op.dead_only && body.animate) continue;
    if (!op.ignore_clothes && covered) continue;
    if (op.part_any && !op.part_any.some((tag) => tags.includes(tag))) continue;
    if (op.part_none && op.part_none.some((tag) => tags.includes(tag))) continue;
    if (op.requires && !op.requires.every((flag) => flags.includes(flag))) continue;
    if (op.any && !op.any.some((flag) => flags.includes(flag))) continue;
    if (op.blocked && op.blocked.some((flag) => flags.includes(flag))) continue;

    if (op.limb === "amputate" && sockets.some((sock) => sock.seated)) continue;
    if (op.revival) {
      const brain = sockets.find((sock) => sock.id === "brain" && sock.seated);
      if (!brain) continue;
      const isRobotic = (brain.tags ?? []).includes("robotic");
      if ((op.revival === "mechanic") !== isRobotic) continue;
    }

    if (op.organ) {
      const reachable = sockets.filter((sock) =>
        (sock.requires ?? []).every((flag) => flags.includes(flag)),
      );
      if (op.organ === "remove" && !reachable.some((sock) => sock.seated)) continue;
      if (op.organ === "insert" && !reachable.some((sock) => !sock.seated)) continue;
      if (
        op.organ === "repair" &&
        !reachable.some(
          (sock) =>
            sock.seated &&
            sock.damaged &&
            (!op.organ_tag || (sock.tags ?? []).includes(op.organ_tag)) &&
            (!op.organ_any || op.organ_any.some((tag) => (sock.tags ?? []).includes(tag))) &&
            (!op.organ_none || !op.organ_none.some((tag) => (sock.tags ?? []).includes(tag))),
        )
      ) {
        continue;
      }
    }
    out.push({
      label: S.tfs(`surgery.op.${op.id}`),
      value: S.tfs(`surgery.tool.${op.recommended_tool}`),
    });
  }
  return out;
}

function patientSection(
  id: string,
  index: number,
  entity: NearbyEntity,
  state: OperatingComputerState,
): UiNode | null {
  const body = entity.body;
  if (!body) return null;
  const rows: ListRow[] = [];
  if (body.label) {
    rows.push({ label: S.tfs("module.procedure.status"), value: body.label });
  }
  for (const reading of body.readouts ?? []) {
    rows.push({ label: reading.label, value: reading.value.toFixed(1) });
  }
  if (body.fluid) {
    const volume = `${body.fluid.liters.toFixed(2)} L`;
    const leakMl = body.fluid.leak_liters_per_s * 1000;
    const value =
      leakMl > 0
        ? S.tfs("module.procedure.fluid.leaking", {
            volume,
            rate: `${leakMl.toFixed(1)} mL`,
          })
        : volume;
    rows.push({ label: S.tfs("module.procedure.fluid"), value });
  }

  const aimed = state.zone ?? "chest";
  const ops = Array.isArray(state.ops) ? state.ops : [];
  for (const part of body.parts ?? []) {
    if (!part.present) {
      if (part.zone === aimed) {
        rows.push({ label: part.label, value: S.tfs("module.procedure.missing") });
        rows.push(...nextStepsForPart(ops, state.covers, entity, part));
      }
      continue;
    }
    const flags = part.flags ?? [];
    if (flags.length === 0 && part.zone !== aimed) continue;
    let stateText = "\u{2014}";
    if (flags.length > 0) {
      const joined = flags.join(", ");
      stateText =
        part.leak_rate > 0
          ? `${joined} \u{00b7} ${(part.leak_rate * ML_PER_MOLE).toFixed(1)} mL/s`
          : joined;
    }
    rows.push({ label: part.label, value: stateText });
    rows.push(...nextStepsForPart(ops, state.covers, entity, part));
  }

  return Section(`${id}/patient/${index}`, entity.name, [
    LabeledList(`${id}/patient/${index}/rows`, rows),
  ]);
}

export function operatingComputerBody(
  id: string,
  doc: DocumentIdentity,
  state: OperatingComputerState,
  live: Live | undefined,
  active: boolean,
): UiNode[] {
  const feed = live?.nearby;
  const entities: NearbyEntity[] = feed?.kind === "entities" ? feed.value : [];
  const out: UiNode[] = [];
  entities.forEach((entity, index) => {
    const section = patientSection(id, index, entity, state);
    if (section) out.push(section);
  });
  if (out.length === 0) {
    out.push(text(`${id}/empty-patients`, S.tfs("ui.operating_computer.no_patients"), ["notice"]));
  }
  const zones = Array.isArray(state.zones) ? state.zones : [];
  if (zones.length > 0) {
    const current = state.zone ?? "";
    const buttons = zones.map((zone) =>
      press(
        `${id}/zone/${zone.id}`,
        zone.label,
        scriptAction(doc, "set_zone", zone.id),
        {
          variant: current === zone.id ? "selected" : "default",
          disabled: !active || current === zone.id,
        },
      ),
    );
    out.push(
      Section(`${id}/target`, S.tfs("module.procedure.target"), [
        row(`${id}/zones`, buttons, { gap: 4 }),
      ]),
    );
  }
  return out;
}
