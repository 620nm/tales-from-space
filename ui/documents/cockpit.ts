// Cockpit document for piloted vehicles: embeds the interactive remote
// viewport and nested gameplay HUD when linked, with Resume/Exit/Eject and cargo rows.
import type { Json, UiNode } from "@lunatic/ui";
import { Pane, Stack, Viewport } from "@lunatic/ui";
import type { DocumentIdentity, DocumentState, ModuleState, PanelDocument, ScriptState } from "../document-model";
import { documentAction, scriptAction } from "../document-action";
import type { RemoteHudRenderer } from "../documents-desktop";
import { isCameraGeneration, isValidCameraKey, remoteHudScope } from "../hud-scope";
import type { GameplayView } from "../model";
import { tfs } from "../strings";
import { icon, panel, press, some, text } from "../view";

interface CockpitCargoRow {
  index?: number;
  name?: string;
}

interface CockpitData {
  kind: "cockpit";
  camera_key?: string;
  vehicle_name?: string;
  vehicle_sprite?: string;
  integrity?: number;
  max_integrity?: number;
  cargo_count?: number;
  cargo_capacity?: number;
  linked?: boolean;
  exiting?: boolean;
  cargo?: CockpitCargoRow[];
}

export function isCockpit(data: Json | undefined): data is Json & CockpitData {
  return data !== null && typeof data === "object" && !Array.isArray(data) && data.kind === "cockpit";
}

function activeRemote(view?: GameplayView) {
  const remote = view?.state.remote;
  return remote?.active === true && isValidCameraKey(remote.camera)
    && isCameraGeneration(remote.generation)
    ? remote : null;
}

/** Returns the active camera key when an open cockpit document matches `view.state.remote`. */
export function openRemoteCockpitCamera(
  view: GameplayView,
  panelDocuments?: readonly PanelDocument[],
): string | null {
  const remote = activeRemote(view);
  if (!remote) return null;
  for (const doc of panelDocuments ?? Object.values(view.documents ?? {})) {
    const state = doc.state as Partial<DocumentState> | undefined;
    if (!state || (state.status !== undefined && state.status < 2)) continue;
    const data = state.document === "script"
      ? (state as Partial<ScriptState>).data
      : (state as Partial<ModuleState>).script?.data;
    if (isCockpit(data) && data.linked && data.camera_key === remote.camera) {
      return data.camera_key;
    }
  }
  return null;
}

export function cockpitPane(
  id: string,
  doc: DocumentIdentity,
  state: Partial<ScriptState>,
  active: boolean,
  view?: GameplayView,
  renderRemoteHud?: RemoteHudRenderer,
): UiNode {
  const data = state.data as Json & CockpitData;
  const cameraKey = typeof data.camera_key === "string" ? data.camera_key : "";
  const validCamera = isValidCameraKey(cameraKey);
  const remote = activeRemote(view);
  const linked = Boolean(data.linked) && remote?.camera === cameraKey;
  const vehicleName = data.vehicle_name ?? doc.title;
  const integrity = typeof data.integrity === "number" ? data.integrity : 0;
  const maxIntegrity = typeof data.max_integrity === "number" ? data.max_integrity : 0;
  const cargoCount = typeof data.cargo_count === "number" ? data.cargo_count : 0;
  const cargoCap = typeof data.cargo_capacity === "number" ? data.cargo_capacity : 0;
  const canAct = (name: string): boolean =>
    active && Boolean(state.actions?.some((offered) => offered.id === name));
  const badgeKey = linked
    ? "ui.cockpit.active_badge"
    : data.exiting
      ? "ui.cockpit.exiting_badge"
      : "ui.cockpit.suspended_badge";
  const controls = some(
    !linked && !data.exiting
      ? press(`${id}/resume`, tfs("ui.cockpit.resume"), documentAction(doc, "resume", {}), {
          disabled: !canAct("resume"),
        })
      : null,
    press(`${id}/exit`, tfs("ui.cockpit.exit"), documentAction(doc, "exit", {}), {
      disabled: !canAct("exit") || Boolean(data.exiting),
    }),
    press(`${id}/eject`, tfs("ui.cockpit.eject"), documentAction(doc, "eject", {}), {
      disabled: !canAct("eject"),
    }),
  );
  const toolbar = Stack(`${id}/heading`, some(
    data.vehicle_sprite ? icon(`${id}/vehicle-icon`, data.vehicle_sprite, vehicleName) : null,
    text(`${id}/vehicle-name`, vehicleName, ["workspace-machine-name"]),
    text(
      `${id}/integrity`,
      tfs("ui.cockpit.integrity", { value: integrity, max: maxIntegrity }),
      ["hint"],
    ),
    cargoCap > 0
      ? text(
          `${id}/cargo-count`,
          tfs("ui.cockpit.cargo_count", { count: cargoCount, cap: cargoCap }),
          ["hint"],
        )
      : null,
    text(`${id}/spacer`, "", ["grow"]),
    text(`${id}/badge`, tfs(badgeKey), ["statusmark", "remote-link-badge"]),
    Stack(`${id}/controls`, controls, { gap: 4, align: "center" }),
  ), { gap: 8, align: "center", cls: ["workspace-frame", "computer-toolbar"], style: { width: "100%" } });

  const stageChildren: UiNode[] = [];
  if (!validCamera) {
    stageChildren.push(text(`${id}/no-signal`, tfs("ui.cockpit.suspended"), ["workspace-offline"]));
  } else if (linked && remote) {
    stageChildren.push(Viewport({
      id: `${id}/viewport`,
      camera: cameraKey,
      interactive: true,
      label: vehicleName,
      cls: ["remote-viewport"],
      style: { position: "absolute", left: 0, top: 0, right: 0, bottom: 0 },
    }));
    if (renderRemoteHud) {
      const remoteView: GameplayView = {
        body: remote.body,
        state: remote.state ?? {},
        documents: remote.documents ?? {},
        log: remote.log ?? [],
      };
      stageChildren.push(panel(
        `${id}/hud`,
        renderRemoteHud(remoteView, remoteHudScope(cameraKey, remote.generation)),
        {
          cls: ["hud", "remote-hud-layer"],
          style: { position: "absolute", left: 0, top: 0, right: 0, bottom: 0 },
        },
      ));
    }
  } else {
    stageChildren.push(panel(
      `${id}/suspended`,
      [text(`${id}/suspended/text`, tfs("ui.cockpit.suspended"), ["remote-status-note"])],
      {
        cls: ["hud", "remote-status-overlay"],
        style: { position: "absolute", left: 0, top: 0, right: 0, bottom: 0 },
      },
    ));
  }
  const stage = panel(`${id}/stage`, stageChildren, {
    cls: ["remote-screen-stage"],
    style: { width: "100%", minHeight: 0, position: "relative" },
  });

  const cargoRows = Array.isArray(data.cargo) ? data.cargo : [];
  const cargoStrip = cargoRows.length > 0
    ? Stack(`${id}/cargo`, cargoRows.map((row, idx) => {
        const cargoIndex = typeof row.index === "number" ? row.index : idx + 1;
        return Stack(`${id}/cargo/${cargoIndex}`, [
          text(`${id}/cargo/${cargoIndex}/name`, row.name ?? tfs("ui.cockpit.cargo_item"), ["grow"]),
          press(
            `${id}/cargo/${cargoIndex}/unload`,
            tfs("ui.cockpit.unload"),
            scriptAction(doc, "unload", String(cargoIndex)),
            { disabled: !canAct("unload") || Boolean(data.exiting) },
          ),
        ], { gap: 4, align: "center" });
      }), { gap: 4, cls: ["workspace-frame"] })
    : null;

  return Pane(id, some(toolbar, stage, cargoStrip), {
    cls: ["computer-screen", "computer-remote"],
    style: { width: 1120, maxWidth: "100%" },
  });
}
