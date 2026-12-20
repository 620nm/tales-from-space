// The gas turbine control window (content/lib/power/gas_turbine_console.luau):
// shared by local `turbine_computer` consoles and remote laptop `.app` windows.
// Pins Control | Networking | Logs tabs in the toolbar, keeping the rotor's
// telemetry and intake valve on Control, network & clients on Networking, and
// audit history on Logs.
import type { ListRow, UiNode } from "@lunatic/ui";
import { Gauge, LabeledList, Section } from "@lunatic/ui";
import type { DocumentIdentity, TurbineState } from "./document-model";
import { documentAction, scriptAction } from "./document-action";
import { auditHistoryPanel, defaultAuditActionLabel } from "./documents/audit-history";
import { networkPanel } from "./documents/network-panel";
import { rangeDial } from "./documents/range-dial";
import {
  embeddedClientsSection,
  embeddedTabs,
  type EmbeddedSystemFields,
} from "./documents-embedded";
import { press, row, text } from "./view";
import * as S from "./strings";

// The valve as tg's `regulate` fraction (turbine_computer.dm:118), stepped
// by one percent; the server clamps what it is sent.
const VALVE_MIN = 0.01;
const VALVE_MAX = 1;
const VALVE_STEP = 0.01;
const spell = (fraction: number): string => fraction.toFixed(2);

const finite = (value: number | undefined): number =>
  typeof value === "number" && Number.isFinite(value) ? value : 0;
const whole = (value: number | undefined): string => Math.round(finite(value)).toString();

/** The readings a linked, whole line discloses. */
function readings(state: TurbineState): ListRow[] {
  return [
    { label: S.tfs("ui.turbine.rpm"), value: S.tfs("ui.turbine.rpm_value", { value: whole(state.rpm) }) },
    { label: S.tfs("ui.turbine.max_rpm"), value: S.tfs("ui.turbine.rpm_value", { value: whole(state.max_rpm) }) },
    { label: S.tfs("ui.turbine.intake_k"), value: S.tfs("ui.turbine.kelvin", { value: whole(state.intake_k) }) },
    { label: S.tfs("ui.turbine.max_temperature"), value: S.tfs("ui.turbine.kelvin", { value: whole(state.max_temperature_k) }) },
    { label: S.tfs("ui.turbine.power"), value: S.tfs("ui.turbine.kilowatts", { value: (finite(state.power_w) / 1000).toFixed(1) }) },
  ];
}

function turbineAuditAction(action: string, detail?: string | null): string {
  if (action === "start") return S.tfs("ui.turbine.audit_start");
  if (action === "stop") return S.tfs("ui.turbine.audit_stop");
  if (action === "set_intake") {
    return S.tfs("ui.turbine.audit_set_intake", { value: detail ?? "" });
  }
  return defaultAuditActionLabel(action, detail);
}

function valve(id: string, doc: DocumentIdentity, state: TurbineState, active: boolean): UiNode {
  const clamp = (to: number): number =>
    Math.max(VALVE_MIN, Math.min(VALVE_MAX, Math.round(to * 100) / 100));
  const value = clamp(finite(state.intake));
  const send = (to: number) => scriptAction(doc, "regulate", spell(clamp(to)));
  return rangeDial(`${id}/valve`, {
    label: S.tfs("ui.turbine.intake"),
    value,
    min: VALVE_MIN,
    max: VALVE_MAX,
    step: VALVE_STEP,
    decimals: 2,
    scale: "logit",
    bookmarks: [
      { value: 0.25, label: S.tfs("ui.turbine.percent", { value: "25" }) },
      { value: 0.5, label: S.tfs("ui.turbine.percent", { value: "50" }) },
      { value: 1, label: S.tfs("ui.turbine.percent", { value: "100" }) },
    ],
    manualInput: true,
    showBookmarkChips: true,
    disabled: !active,
    inputId: id,
    lowerId: `${id}/down`,
    raiseId: `${id}/up`,
    onCommit: (next) => send(next),
  });
}

/** The working turbines on the hub, each one press away from being linked. */
function candidates(id: string, doc: DocumentIdentity, state: TurbineState, active: boolean): UiNode {
  const rows = (Array.isArray(state.candidates) ? state.candidates : []).slice(0, 32);
  const items = rows.map((candidate, index) => {
    const mac = candidate.mac ?? "";
    const picked = candidate.selected === true;
    return row(`${id}/candidate/${index}`, [
      text(`${id}/candidate/${index}/name`, candidate.name ?? mac, ["grow", "list-label"]),
      text(`${id}/candidate/${index}/address`, mac, ["hint"]),
      press(`${id}/candidate/${index}/select`, S.tfs(picked ? "ui.turbine.linked_label" : "ui.turbine.select"),
        scriptAction(doc, "select", mac), { variant: picked ? "selected" : "default", disabled: !active || !mac || picked }),
    ], { cls: ["list-row"] });
  });
  return Section(`${id}/candidates`, S.tfs("ui.turbine.candidates"), [
    ...items,
    ...(items.length ? [] : [text(`${id}/candidates/empty`, S.tfs("ui.turbine.none"), ["notice"])]),
  ]);
}

function turbineControlBody(
  id: string,
  doc: DocumentIdentity,
  state: TurbineState,
  embedded: EmbeddedSystemFields,
  active: boolean,
): UiNode[] {
  if (embedded.source_mode === "remote_app" && embedded.network_online === false) {
    return [text(`${id}/offline`, S.tfs("ui.turbine.remote_offline"), ["notice"])];
  }
  if (embedded.revoked === true) {
    return [
      text(`${id}/revoked`, S.tfs("ui.turbine.remote_revoked"), ["notice"]),
      candidates(id, doc, state, active),
    ];
  }
  if (state.linked !== true) {
    return [text(`${id}/unlinked`, S.tfs("ui.turbine.unlinked"), ["notice"]), candidates(id, doc, state, active)];
  }
  if (state.connected !== true) {
    return [text(`${id}/disconnected`, S.tfs("ui.turbine.disconnected"), ["notice"]), candidates(id, doc, state, active)];
  }
  const running = state.active === true;
  const integrity = Math.max(0, Math.min(100, finite(state.integrity)));
  return [
    // Not `/status`: ui/documents.ts draws the window's footer under that id.
    Section(`${id}/turbine`, S.tfs("ui.turbine.status"), [
      row(`${id}/power`, [
        text(`${id}/power/state`, S.tfs(running ? "ui.turbine.running" : "ui.turbine.stopped"), ["grow", "list-label"]),
        // No input: `toggle_power` is declared with no value (limit 0), and the
        // engine drops an act carrying one, so the press sends `{}`.
        press(`${id}/toggle_power`, S.tfs(running ? "ui.turbine.stop" : "ui.turbine.start"), documentAction(doc, "toggle_power", {}), {
          variant: running ? "selected" : "primary", disabled: !active,
        }),
      ], { cls: ["list-row"] }),
      valve(`${id}/regulate`, doc, state, active),
      row(`${id}/integrity`, [
        text(`${id}/integrity/label`, S.tfs("ui.turbine.integrity"), ["grow", "list-label"]),
        text(`${id}/integrity/value`, S.tfs("ui.turbine.percent", { value: integrity.toFixed(0) }), ["list-value"]),
      ], { cls: ["list-row"] }),
      Gauge(`${id}/integrity/gauge`, integrity / 100, {
        tone: integrity >= 60 ? "on" : integrity >= 40 ? "idle" : "off",
      }),
      LabeledList(`${id}/readings`, readings(state)),
    ]),
    candidates(id, doc, state, active),
  ];
}

/** Split the gas turbine console into pinned embedded tabs and active tab body. */
export function turbineParts(
  id: string,
  doc: DocumentIdentity,
  state: TurbineState,
  active: boolean,
): { toolbar: UiNode[]; body: UiNode[] } {
  const embedded = state as TurbineState & EmbeddedSystemFields;
  const { tab, bar } = embeddedTabs(id, doc, embedded);
  let body: UiNode[];
  if (tab === "network") {
    body = networkPanel(id, doc, embedded.network, active, {
      clients: embeddedClientsSection(id, doc, embedded, active),
    });
  } else if (tab === "logs") {
    body = [auditHistoryPanel(id, embedded.history, { actionLabel: turbineAuditAction })];
  } else {
    body = turbineControlBody(id, doc, state, embedded, active);
  }
  return { toolbar: [bar], body };
}
