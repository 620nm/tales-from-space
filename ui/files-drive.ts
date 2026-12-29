// One drive of the workspace: its letter over the files on it, the
// store's readings and the presses that make a file under them.
import type { UiNode } from "@lunatic/ui";
import { Button, Stack } from "@lunatic/ui";
import type { DocumentIdentity, FileRow, ModuleState, StoreRow } from "./document-model";
import type { DesktopApp } from "./files-editor";
import { documentAction } from "./document-action";
import { bodyId, guard } from "./files-buffer";
import { createFilePress } from "./files-create";
import { renderLabel } from "./labels";
import { column, icon, press, row, screen, some, text } from "./view";
import * as S from "./strings";

/** Drive letters per engine store drive: an owner's own store A:, the disk
 *  in its slot B: (engine `docs/tgui/files.md`). */
const LETTER: Record<string, string> = { host: "ui.workspace.drive_a", media: "ui.workspace.drive_b" };

/** Where a drive's files copy to: the store the opposite pane shows, the
 *  press's id suffix, and its caption. */
export interface CopyTarget { store: StoreRow; suffix: string; label: string }

/** Host app rows draw Launch inline and defer binding until both drives exist. */
export interface DesktopDrives {
  byUid: ReadonlyMap<number, DesktopApp>;
  host: FileRow[];
  media: FileRow[];
  pending: { id: string; uid: number }[];
}

export function driveLetter(drive?: string): string {
  return LETTER[drive ?? "host"] ?? LETTER.host!;
}

/** The drive a store row is: its `drive`, or its side on a plain panel. */
function driveOf(store: StoreRow): string {
  return store.drive ?? (store.key === "media" ? "media" : "host");
}

/** A plain desktop's copy into its one other drive: a bare Copy. */
export function plainCopy(store: StoreRow): CopyTarget {
  return { store, suffix: "copy", label: S.COPY };
}

export function drivePane(id: string, doc: DocumentIdentity, state: Partial<ModuleState>, store: StoreRow,
  active: boolean, copy?: CopyTarget, appFiles?: DesktopDrives,
  groupedFiles?: readonly FileRow[]): UiNode {
  const side = store.key ?? "host";
  const key = `${id}/drive/${side}`;
  const full = store.used >= store.capacity || store.count >= store.count_cap;
  const files = appFiles && (side === "host" || side === "media")
    ? appFiles[side]
    : groupedFiles ?? (state.files ?? []).filter((file) => file.store === side);
  return screen(key, {
    toolbar: [
      text(`${key}/letter`, S.tfs(driveLetter(driveOf(store))), ["workspace-drive-title"]),
      text(`${key}/name`, renderLabel(store.label), ["hint"]),
    ],
    body: files.length ? files.map((file, index) =>
      fileRow(id, doc, `${key}/file/${index}`, file, side, active, copy, appFiles))
      : [text(`${key}/empty`, S.tfs("ui.workspace.empty"), ["hint"])],
    footer: [Stack(`${key}/foot`, some(
      full ? text(`${key}/full`, S.tfs("ui.workspace.full"), ["workspace-drive-full"]) : null,
      text(`${key}/capacity`, S.storeUse(store.used, store.capacity, store.count, store.count_cap), ["hint"]),
      createFilePress(id, store, state.create?.[side] ?? [], active),
      driveOf(store) === "media" ? press(`${key}/eject`, S.tfs("ui.workspace.eject"),
        guard(id, documentAction(doc, "toggle", { field: "media_eject", option: store.binding }), side),
        { submit: bodyId(id), disabled: !active }) : null,
    ), { dir: "column", gap: 4, cls: ["grow"] })],
  }, { cls: ["workspace-frame"] });
}

function fileIcon(ext: string, appSprite?: string): string {
  if (appSprite) return appSprite;
  if (ext === "app") return "file_disl";
  if (ext === "rd") return "floppy_disk_dna";
  return `file_${ext}`;
}

/** A file uses eight nodes, plus Launch on a plain desktop's host drive.
 *  Compact rows keep two full drives inside the tree and bridge budgets. */
function fileRow(
  id: string, doc: DocumentIdentity, item: string, file: FileRow, side: string,
  active: boolean, copy?: CopyTarget, appFiles?: DesktopDrives,
): UiNode {
  const option = `${side}:${file.uid}:${file.binding}`;
  const appFile = side === "host" && file.ext === "app";
  const app = appFile ? appFiles?.byUid.get(file.uid) : undefined;
  return column(item, [
    row(`${item}/head`, some(
      icon(`${item}/icon`, fileIcon(file.ext, app?.sprite)),
      press(`${item}/open`, S.fileName(file.name, file.ext), guard(id, documentAction(doc, "toggle", { field: "file_open", option })),
        { variant: file.open ? "selected" : "default", disabled: !active, submit: bodyId(id), cls: ["workspace-file-name"] }),
      text(`${item}/size`, S.bytes(file.size), ["fsize"]),
    ), { cls: ["workspace-file-head"] }),
    row(`${item}/actions`, some(
      appFile && appFiles ? appLaunchButton(item, file, active, appFiles) : null,
      file.fixed ? text(`${item}/read-only`, S.tfs("ui.files.read_only"), ["chip", "chip-key"]) : null,
      copy ? press(`${item}/${copy.suffix}`, copy.label,
        documentAction(doc, "text", { field: "file_copy", option: `${option}:${copy.store.binding}`, text: file.name }),
        { disabled: !active }) : null,
      file.fixed ? null : press(`${item}/delete`, S.DELETE, guard(id, documentAction(doc, "toggle", { field: "file_delete", option }), side),
        { submit: bodyId(id), variant: "danger", disabled: !active }),
    ), { cls: ["workspace-file-actions"] }),
  ], { cls: ["workspace-file", ...(file.open ? ["workspace-file-selected"] : [])] });
}

function appLaunchButton(item: string, file: FileRow, active: boolean, appFiles: DesktopDrives): UiNode {
  const id = `${item}/launch`;
  appFiles.pending.push({ id, uid: file.uid });
  return Button(id, S.tfs("ui.desktop.launch_app"), {
    event: id,
    variant: "primary",
    disabled: !active,
  });
}
