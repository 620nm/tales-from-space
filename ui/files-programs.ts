// The Programs page: one row per slot with what it runs, and, in a contact
// workspace, how that stands to its stock program: the lines that differ and
// the factory reset (docs/LAPTOP.md; engine `docs/tgui/editor.md`).
import type { UiNode } from "@lunatic/ui";
import { Dialog, Notice, Stack } from "@lunatic/ui";
import type { DocumentIdentity, FileRow, ModuleState, ProgramSlotRowState } from "./document-model";
import { documentAction } from "./document-action";
import { guard } from "./files-buffer";
import { renderLabel } from "./labels";
import { column, panel, press, row, some, text, type Handler } from "./view";
import { sliceUtf8 } from "./writing-text";
import * as S from "./strings";
const SOURCE_EXTS = new Set(["disl"]);
/** Changed lines drawn per side: the tree's node and byte budgets are shared
 *  with the slot rows (docs/pack-ui/components.md). What is cut says so. */
const SIDE_LINES = 100;
/** One text node's share of a line, inside the protocol's text limit. */
const LINE_BYTES = 4000;

/** The slot whose differences are open and the one asking to be reset, by
 *  workspace scope id; never sent. */
interface ProgramPage { compared?: string; resetting?: string }
export const programPages = new Map<string, ProgramPage>();

function rememberPage(id: string, change: ProgramPage): void {
  programPages.set(id, { ...programPages.get(id), ...change });
}

interface PreparedProgramFiles {
  loadable: { uid: number; binding: string; label: string }[];
  hostFilesByUid: ReadonlyMap<number, FileRow> | undefined;
}

function prepareProgramFiles(
  files: ModuleState["files"],
  slots: ProgramSlotRowState[],
  contact: boolean,
): PreparedProgramFiles {
  const indexStockFiles = contact && slots.some((slot) => slot.altered && slot.stock != null && slot.uid != null);
  const hostFilesByUid = indexStockFiles ? new Map<number, FileRow>() : undefined;
  const loadable: PreparedProgramFiles["loadable"] = [];
  if (slots.length) {
    for (const file of files ?? []) {
      if (file.store !== "host") continue;
      if (hostFilesByUid && !hostFilesByUid.has(file.uid)) hostFilesByUid.set(file.uid, file);
      if (SOURCE_EXTS.has(file.ext)) {
        loadable.push({
          uid: file.uid,
          binding: file.binding,
          label: S.programLoad(S.fileName(file.name, file.ext)),
        });
      }
    }
  }
  return { loadable, hostFilesByUid };
}

function hostStoreBinding(state: Partial<ModuleState>): string {
  return state.stores?.find((store) => store.key === "host")?.binding ?? "";
}

/** What a slot act names: the slot and the store the slots load from. */
function slotOption(slot: ProgramSlotRowState, hostBinding: string): string {
  return `${slot.id}:${hostBinding}`;
}

/** A read-only native summary that remains visible above every workspace page. */
export function programSummary(
  id: string,
  doc: DocumentIdentity,
  state: Partial<ModuleState>,
  _active: boolean,
  openPrograms: Handler,
  submit?: string,
): UiNode | null {
  const slots = state.program_slots;
  if (!slots?.length) return null;
  return Stack(`${id}/program-summary`, slots.map((slot: ProgramSlotRowState, index) => {
    const key = `${id}/program-summary/${index}`;
    const detail = slot.file ?? (slot.state ? renderLabel(slot.state) : "");
    return row(key, some(
      press(`${key}/open`, slot.id, openPrograms, { variant: "default", ...(submit ? { submit } : {}) }),
      text(`${key}/state`, detail, ["hint", "grow"]),
      text(`${key}/stats`, S.programStats(slot.runs ?? 0, slot.faults ?? 0), ["fsize"]),
    ), { cls: ["workspace-program-summary"] });
  }), { gap: 4, align: "center", cls: ["workspace-program-strip"] });
}

/** `contact` is a workspace reached through a held laptop: only there does a
 *  row say how its program stands to stock. */
export function programSlotRows(
  id: string,
  doc: DocumentIdentity,
  state: Partial<ModuleState>,
  active: boolean,
  contact: boolean,
): UiNode {
  const slots = state.program_slots ?? [];
  const { loadable, hostFilesByUid } = prepareProgramFiles(state.files, slots, contact);
  let hostBinding: string | undefined;
  const rows = slots.map((slot: ProgramSlotRowState, index) => {
    const key = `${id}/program/${index}`;
    return column(
      key,
      some(
        row(
          `${key}/head`,
          some(
            text(`${key}/id`, slot.id, ["grow", "list-label"]),
            text(`${key}/state`, slot.state ? renderLabel(slot.state) : "", ["hint"]),
            slot.file ? text(`${key}/file`, slot.file, ["fname"]) : null,
            text(
              `${key}/stats`,
              S.programStats(slot.runs ?? 0, slot.faults ?? 0),
              ["fsize"],
            ),
            slot.uid !== null && slot.uid !== undefined
              ? press(
                  `${key}/unload`,
                  S.UNLOAD,
                  documentAction(doc, "toggle", {
                    field: "program_unload",
                    option: slotOption(slot, hostBinding ??= hostStoreBinding(state)),
                  }),
                  { variant: "default", disabled: !active },
                )
              : null,
          ),
          { cls: ["list-row"] },
        ),
        ...(contact ? stockRows(id, key, doc, slot, active, hostFilesByUid) : []),
        loadable.length
          ? Stack(
              `${key}/load`,
              loadable.map((file, i) =>
                press(
                  `${key}/load/${i}`,
                  file.label,
                  documentAction(doc, "toggle", {
                    field: "program_load",
                    option: `${slot.id}:${file.uid}:${file.binding}`,
                  }),
                  { variant: "default", disabled: !active },
                ),
              ),
              { gap: 4, wrap: true },
            )
          : null,
      ),
    );
  });
  const fault = programFault(state);
  return column(
    `${id}/programs`,
    some(
      text(`${id}/programs/title`, S.PROGRAM, ["section-title"]),
      fault ? Notice(`${id}/programs/failed`, S.tfs(fault), { tone: "off" }) : null,
      ...rows,
    ),
    { cls: ["card"] },
  );
}

/** What the laptop's own view says of a device whose program is no use
 *  (content/lib/laptop_contact.luau `FAULTS`), as the sentence to show. */
function programFault(state: Partial<ModuleState>): string | undefined {
  const data = state.script?.data;
  const fault = data && typeof data === "object" && !Array.isArray(data)
    ? (data as { fault?: unknown }).fault : undefined;
  return fault === "box" || fault === "chamber" ? `ui.files.program_failed_${fault}` : undefined;
}

/** Whether the slot runs its stock program, the press that shows how it
 *  differs, the reset, and under them the differences while they are open.
 *  The reset stands on an unaltered slot too: a save that did not compile
 *  leaves its text in the file under a stock program still running. */
function stockRows(
  id: string,
  key: string,
  doc: DocumentIdentity,
  slot: ProgramSlotRowState,
  active: boolean,
  hostFilesByUid: ReadonlyMap<number, FileRow> | undefined,
): UiNode[] {
  if (slot.stock == null) return [];
  const file = slot.altered && slot.uid != null ? hostFilesByUid?.get(slot.uid) : undefined;
  const open = slot.altered && slot.changes !== undefined && programPages.get(id)?.compared === slot.id;
  const compare = (): void => rememberPage(id, { compared: slot.id });
  // The differences are sent only for the open file, so showing them opens it.
  const show: Handler = slot.changes !== undefined || !file
    ? () => { compare(); return undefined; }
    : guard(id, documentAction(doc, "toggle", {
        field: "file_open", option: `host:${file.uid}:${file.binding}`,
      }), undefined, compare);
  return some(
    row(`${key}/stock`, some(
      text(`${key}/stock/state`, !slot.altered ? S.PROGRAM_STOCK
        : slot.uid == null ? S.programStopped(slot.stock) : S.programAltered(slot.stock),
      ["grow", slot.altered ? "tone-idle" : "tone-on"]),
      !file ? null : open
        ? press(`${key}/compare`, S.PROGRAM_COMPARE_HIDE,
            () => { rememberPage(id, { compared: undefined }); return undefined; }, { variant: "selected" })
        : press(`${key}/compare`, S.PROGRAM_COMPARE, show, { disabled: !active }),
      press(`${key}/reset`, S.PROGRAM_RESET,
        () => { rememberPage(id, { resetting: slot.id }); return undefined; }, { disabled: !active }),
    ), { cls: ["list-row"] }),
    open ? differences(`${key}/diff`, slot) : null,
  );
}

/** Each run of changed lines, stock beside running where the screen has the
 *  width and above it where it has not. */
function differences(key: string, slot: ProgramSlotRowState): UiNode {
  const changes = slot.changes ?? [];
  const truncated = slot.changes_truncated === true;
  const room = { removed: SIDE_LINES, added: SIDE_LINES };
  let cut = truncated;
  const runs: UiNode[] = [];
  for (const [index, change] of changes.entries()) {
    if (!room.removed && !room.added) { cut = true; break; }
    const half = (side: "removed" | "added", heading: string, from: number): UiNode => {
      const id = `${key}/${index}/${side}`;
      const lines = change[side].slice(0, room[side]);
      room[side] -= lines.length;
      const short = lines.length < change[side].length;
      cut ||= short;
      // The last run sent may have lost a whole side on the way.
      const unsure = short || (truncated && index === changes.length - 1);
      return column(id, [
        text(`${id}/head`, heading, ["hint"]),
        ...(lines.length ? lines.flatMap((line, n) => changedLine(`${id}/${n}`, side, from + n, line))
          : [text(`${id}/none`, unsure ? S.PROGRAM_DIFF_CUT : S.PROGRAM_DIFF_NONE, ["hint"])]),
      ], { style: { minWidth: 0 } });
    };
    runs.push(panel(`${key}/${index}`, [
      half("removed", S.programDiffStock(change.stock_line), change.stock_line),
      half("added", S.programDiffRunning(change.line), change.line),
    ], { cls: ["workspace-control-grid"] }));
  }
  return column(key, [
    ...(cut ? [Notice(`${key}/cut`, S.PROGRAM_DIFF_CUT, { tone: "off" })] : []),
    ...runs,
  ], { cls: ["workspace-diff"] });
}

/** A line under its number and its `-` or `+`. The mark has a box of its own,
 *  so no line can wrap into one; a line too long for one node takes more. */
function changedLine(id: string, side: "removed" | "added", number: number, line: string): UiNode[] {
  const parts: UiNode[] = [];
  let rest = line.replace(/\r?\n$/, "");
  do {
    const part = sliceUtf8(rest, LINE_BYTES);
    rest = rest.slice(part.length);
    const key = parts.length ? `${id}/more/${parts.length}` : id;
    parts.push(Stack(key, [
      text(`${key}/number`, parts.length ? "" : `${side === "removed" ? "-" : "+"} ${number}`, ["stamp"], { width: 48 }),
      text(`${key}/text`, part, ["said"]),
    ], { gap: 8, align: "start", cls: [`workspace-diff-${side}`] }));
  } while (rest);
  return parts;
}

/** Asks before a factory reset, and stays until the act leaves: a draft in
 *  the way goes through the workspace's own unsaved-work guard first. */
export function programResetDialog(
  id: string, doc: DocumentIdentity, state: Partial<ModuleState>, active: boolean,
): UiNode | null {
  const asked = programPages.get(id)?.resetting;
  const slot = asked === undefined ? undefined : state.program_slots?.find((item) => item.id === asked);
  if (slot?.stock == null) return null;
  const key = `${id}/programs/reset`;
  // The file the reset writes, by what it is called now.
  const kept = slot.stock_uid == null ? undefined
    : state.files?.find((file) => file.store === "host" && file.uid === slot.stock_uid);
  const stock = kept ? S.fileName(kept.name, kept.ext) : slot.stock;
  const close = (): void => rememberPage(id, { resetting: undefined });
  return Dialog(key, {
    title: S.programResetTitle(slot.id),
    body: some(
      text(`${key}/detail`, S.programResetDetail(stock)),
      // With no such file known it may stand under another name, or be gone.
      kept || slot.file === slot.stock ? null : text(`${key}/elsewhere`, S.programResetElsewhere(slot.stock)),
    ),
    actions: [
      press(`${key}/cancel`, S.tfs("ui.files.cancel"), () => { close(); return undefined; }, { variant: "default" }),
      press(`${key}/confirm`, S.PROGRAM_RESET, guard(id, documentAction(doc, "toggle", {
        field: "program_restore", option: slotOption(slot, hostStoreBinding(state)),
      }), "host", close), { variant: "danger", disabled: !active }),
    ],
  }, { initialFocus: `${key}/cancel`, dismissEvent: `${key}/cancel`, dismissLabel: S.tfs("ui.files.cancel") });
}
