import { Stack, type UiNode } from "@lunatic/ui";
import { tfs } from "../../strings";
import { text } from "../../view";
import type { StaffLocalState } from "../actions";
import { refKey, type StaffCase } from "../model";
import { localButton } from "../shared/actions";
import { OPERATOR_REASON, OUTCOME_LABEL } from "../strings";
import { stringValue } from "./records";

// A timeline row includes an identity card. Slice before making controls so
// both evidence lists, the table and the inspector fit the same guest tree.
export const CASE_PAGE_SIZE = 16;
// The guest contract measures both input values and text nodes in UTF-16 units.
export const CASE_TEXT_LIMIT = 4096;
type History = "notes" | "statuses" | "outcomes";
type List = "references" | "events" | "anchors" | "recipients" | "targets" | History;
interface Positions extends Record<List, number> {
  key: string;
  filter: string;
}
const positions = new WeakMap<StaffLocalState, Positions>();

export function restartCasePages(state: StaffLocalState, list?: List): void {
  if (!list) positions.delete(state);
  else {
    const offsets = positions.get(state);
    if (offsets) offsets[list] = 0;
  }
}

export interface CaseWindow<T> {
  items: T[];
  start: number;
  navigation(id: string, section: string): UiNode | null;
}

/** Keep independent positions for the active case. Targets also exist before case creation. */
export function caseWindow<T>(
  state: StaffLocalState, item: StaffCase | null, list: List, rows: T[], starts?: number[],
): CaseWindow<T> {
  const key = refKey(item?.reference);
  const previous = positions.get(state);
  const filter = refKey(state.recordFilter);
  const offsets = previous?.key === key ? previous
    : { key, filter, references: 0, events: 0, anchors: 0, recipients: 0, targets: 0, notes: 0, statuses: 0, outcomes: 0 };
  if (offsets.filter !== filter) {
    offsets.events = 0;
    offsets.filter = filter;
  }
  positions.set(state, offsets);
  const total = rows.length;
  const last = Math.max(0, (starts?.length ?? Math.ceil(total / CASE_PAGE_SIZE)) - 1);
  if (offsets[list] > last) offsets[list] = 0;
  const page = offsets[list];
  const start = starts?.[page] ?? page * CASE_PAGE_SIZE;
  const end = starts ? starts[page + 1] ?? total : Math.min(start + CASE_PAGE_SIZE, total);
  return {
    items: rows.slice(start, end),
    start,
    navigation(id, section) {
      if (!last) return null;
      const controls = [text(`${id}/range`, tfs("ui.staff.case_page.range", { first: start + 1, end, total }), ["staff-muted"])];
      function go(name: string, caption: string, destination: number) {
        controls.push(localButton(`${id}/${name}`, caption, () => { offsets[list] = destination; }, {
          variant: "ghost", label: tfs("ui.staff.case_page.control", { section, caption }),
        }));
      }
      if (page > 1) go("first", tfs("ui.staff.case_page.first"), 0);
      if (page) go("previous", tfs("ui.staff.case_page.previous"), page - 1);
      if (page < last) go("next", tfs("ui.staff.case_page.next"), page + 1);
      if (page + 1 < last) go("last", tfs("ui.staff.case_page.last"), last);
      return Stack(id, controls, { wrap: true, gap: 4, align: "center" });
    },
  };
}

/** Keep a long record together on its own page without splitting a surrogate pair. */
export function caseText(id: string, value: string, cls: string): UiNode[] {
  const nodes: UiNode[] = [];
  let start = 0;
  do {
    let end = start + CASE_TEXT_LIMIT;
    if (end < value.length && value.codePointAt(end - 1)! > 0xffff) end--;
    nodes.push(text(nodes.length ? `${id}/part/${nodes.length}` : id, value.slice(start, end), [cls]));
    start = end;
  } while (start < value.length);
  return nodes;
}

/** Budget all three histories independently. Page ranges count records, never text fragments. */
export function caseHistory(state: StaffLocalState, item: StaffCase, list: History, caption: string): UiNode[] {
  const rows = item[list];
  if (!rows.length) return [];
  const field = list === "notes" ? "text" : "value";
  const starts = [0];
  let units = 0;
  for (const [index, row] of rows.entries()) {
    const length = stringValue(row[field]).length
      + (list === "outcomes" ? stringValue(row.label).length + stringValue(row.reason).length : 0);
    if (index && (index - starts.at(-1)! >= CASE_PAGE_SIZE || units + length > CASE_TEXT_LIMIT)) {
      starts.push(index);
      units = 0;
    }
    units += length;
  }
  const page = caseWindow(state, item, list, rows, starts);
  const id = `staff/cases/workflow/${item.id}/${list}`;
  const navigation = page.navigation(`${id}/page`, caption);
  const nodes = navigation ? [text(`${id}/title`, caption, ["staff-eyebrow"]), navigation] : [];
  for (const [index, row] of page.items.entries()) {
    const rowId = rows.length === 1 ? id : `${id}/${page.start + index}`;
    nodes.push(...caseText(rowId, stringValue(row[field]), list === "notes" ? "staff-muted" : "staff-mono"));
    if (list === "outcomes") {
      for (const key of ["label", "reason"]) {
        const value = stringValue(row[key]);
        if (!value) continue;
        nodes.push(text(`${rowId}/${key}/title`, key === "label" ? OUTCOME_LABEL : OPERATOR_REASON, ["staff-eyebrow"]),
          ...caseText(`${rowId}/${key}`, value, "staff-muted"));
      }
    }
  }
  return nodes;
}
