// One body of matter, drawn: the shell, its warmth, and one block per
// state present. Formatting delegates to the engine's `@lunatic/ui`
// quantity helpers so a beaker matches examine prose (docs/tgui/matter-block.md).
import type { UiNode } from "@lunatic/ui";
import {
  color,
  fmtMass,
  fmtMoles,
  fmtPressure,
  fmtTemp,
  fmtVolume,
  LabeledList,
} from "@lunatic/ui";
import type { MatterBlock, MatterRow, MatterStateBlock } from "./document-model";
import { column, row, some, text } from "./view";
import * as S from "./strings";

export const kpa = (value: number): string =>
  fmtPressure(value * 1000, { policy: "kpa_anchored" });
export const liters = (value: number): string =>
  fmtVolume(value, { policy: "liters_anchored" });
export const mass = (grams: number): string =>
  fmtMass(grams, { policy: "matter_mass" });
export const moles = (value: number): string =>
  fmtMoles(value, { policy: "mol_anchored" });
export const kelvin = (value: number): string =>
  fmtTemp(value, "kelvin_dot_celsius");
const measure = (phase: string, value: number): string =>
  phase === "gas"
    ? kpa(value)
    : phase === "suspended"
      ? mass(value)
      : liters(value);
const weighed = (grams: number): string => (grams > 0 ? mass(grams) : "");

/** The substance's own color, or nothing where the pack declared none. */
function dot(id: string, hex: string | null | undefined): UiNode | null {
  const paint = hex ? color(hex) : undefined;
  return paint
    ? { id, type: "panel", class: ["dot"], style: { backgroundColor: paint } } // theme-lint: allow the substance's own color
    : null;
}

function stateHeading(state: MatterStateBlock): string {
  const reading = measure(state.phase, state.measure ?? 0);
  if (state.phase === "gas")
    return S.gasHeading(reading, moles(state.moles ?? 0));
  if (state.phase === "liquid") return S.liquidHeading(reading);
  if (state.phase === "suspended") return S.suspendedHeading(reading);
  return S.solidHeading(weighed(state.mass_g ?? 0), reading);
}

function rowLine(phase: string, entry: MatterRow): string {
  const reading = measure(phase, entry.measure ?? 0);
  const amount = moles(entry.moles ?? 0);
  return S.matterRow(
    phase === "solid" ? weighed(entry.mass_g ?? 0) : "",
    reading,
    amount,
  );
}

/** The block itself: the shell's readings, then a heading per state. */
export function matterBlock(id: string, block: MatterBlock): UiNode {
  const shell = LabeledList(`${id}/shell`, [
    { label: S.SHELL, value: liters(block.volume_l ?? 0) },
    { label: S.HEADSPACE, value: liters(block.headspace_l ?? 0) },
    { label: S.TEMPERATURE, value: kelvin(block.temperature_k ?? 0) },
    ...(block.sealed === undefined || block.sealed === null
      ? []
      : [
          {
            label: S.SEAL,
            value: block.sealed ? S.SEALED : S.OPEN_SHELL,
            tone: (block.sealed ? "on" : "idle") as "on" | "idle",
          },
        ]),
  ]);
  const states = (block.states ?? []).flatMap((state, index) => {
    const key = `${id}/state/${index}`;
    return [
      text(`${key}/head`, stateHeading(state), ["mstate"]),
      ...(state.rows ?? []).map((entry, place) =>
        row(
          `${key}/row/${place}`,
          some(
            dot(`${key}/row/${place}/dot`, entry.color),
            text(`${key}/row/${place}/name`, entry.name, ["mname"]),
            text(`${key}/row/${place}/value`, rowLine(state.phase, entry), [
              "mval",
            ]),
          ),
          { cls: ["mrow"] },
        ),
      ),
    ];
  });
  return column(id, [shell, ...states], { cls: ["matter"] });
}
