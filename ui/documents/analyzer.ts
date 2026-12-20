// Handheld gas/matter analyzer modal (`content/items/piping/analyzer.luau`):
// shows the analyzed target's header (sprite, name, location/kind hint,
// optional pressure readout) and reuses `matterBlock` for the substance
// breakdown with color swatches.
import type { ListRow, UiLabel, UiNode } from "@lunatic/ui";
import { LabeledList } from "@lunatic/ui";
import type {
  AnalyzerState,
  DocumentIdentity,
  LiveMatter,
  LiveProperty,
  MatterBlock,
} from "../document-model";
import { renderLabel } from "../labels";
import { kpa, matterBlock } from "../matter-block";
import { column, icon, row, some, text } from "../view";
import * as S from "../strings";

type Live = Record<string, LiveProperty>;

const KIND_KEYS: Record<string, string> = {
  room: "ui.analyzer.kind.room",
  air: "ui.analyzer.kind.room",
  turf: "ui.analyzer.kind.room",
  pipe: "ui.analyzer.kind.pipe",
  conduit: "ui.analyzer.kind.pipe",
  vessel: "ui.analyzer.kind.vessel",
  tank: "ui.analyzer.kind.vessel",
  machine: "ui.analyzer.kind.vessel",
  canister: "ui.analyzer.kind.canister",
};

function labelOrText(value: string | UiLabel | null | undefined): string {
  if (value == null) return "";
  return typeof value === "string" ? value : renderLabel(value);
}

function resolveKind(value: string | UiLabel | null | undefined): string {
  if (!value) return "";
  if (typeof value === "string") {
    const key = KIND_KEYS[value.toLowerCase()];
    return key ? S.tfs(key) : value;
  }
  return renderLabel(value);
}

function liveMatter(live: Live | undefined): LiveMatter | null {
  const prop = live?.matter;
  return prop?.kind === "matter" ? prop.value : null;
}

export function analyzerBody(
  id: string,
  doc: DocumentIdentity,
  state: AnalyzerState,
  live?: Live,
): UiNode[] {
  const targetName =
    labelOrText(state.target_name ?? state.target)
    || (state.target_layer ? S.tfs("ui.analyzer.target.pipe_layer", { layer: state.target_layer }) : "");
  const sprite = state.target_sprite ?? state.sprite ?? null;
  const kindText = resolveKind(state.target_kind ?? state.location);
  const rawMatter = state.matter ?? liveMatter(live);
  const matter: MatterBlock | null = rawMatter
    ? { section: null, ...rawMatter }
    : null;
  const pressureRows: ListRow[] = [];
  if (typeof state.pressure_kpa === "number" && Number.isFinite(state.pressure_kpa)) {
    pressureRows.push({
      label: S.tfs("ui.analyzer.pressure"),
      value: kpa(state.pressure_kpa),
    });
  }

  const out: UiNode[] = [];
  const headerName = targetName || doc.title || S.tfs("ui.analyzer.title");
  if (sprite || targetName || kindText) {
    out.push(
      row(
        `${id}/target`,
        some(
          icon(`${id}/target/icon`, sprite, headerName, ["analyzer-icon"]),
          column(
            `${id}/target/meta`,
            some(
              text(`${id}/target/name`, headerName, ["analyzer-target"]),
              kindText ? text(`${id}/target/kind`, kindText, ["hint"]) : null,
            ),
            { cls: ["grow"] },
          ),
        ),
        { cls: ["card", "analyzer-head"] },
      ),
    );
  }
  if (pressureRows.length) {
    out.push(LabeledList(`${id}/summary`, pressureRows));
  }
  if (matter != null) {
    out.push(matterBlock(`${id}/matter`, matter));
    if (state.empty === true || !matter.states?.length) {
      out.push(text(`${id}/matter/empty`, S.tfs("ui.analyzer.empty_mixture"), ["hint"]));
    }
  } else {
    const emptyMessage = labelOrText(state.notice) || S.tfs("ui.analyzer.empty");
    out.push(text(`${id}/empty`, emptyMessage, ["notice"]));
  }
  return out;
}
