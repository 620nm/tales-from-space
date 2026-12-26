import { Stack, Table, type UiNode, type UiInlineRun } from "@lunatic/ui";
import type { WritingFragment } from "./document-model";
import { text } from "./view";
import { parseWritingMarkup } from "./writing-markup";

/** Native append and UI text limits, measured as UTF-8 bytes. */
export const TEXT_LIMIT = 4096;
export const BODY_LIMIT = 8192;
export const FRAGMENT_LIMIT = 64;
const NODE_LIMIT = 4096;
const RUN_LIMIT = 64;
const WRITING_PREVIEW_LIMIT = 384;
// The paper/fax/copier shell and an optional truncation notice sit outside
// the renderer's node list; reserve both before admitting a table projection.
const MARKUP_CHILD_LIMIT = WRITING_PREVIEW_LIMIT - 2;

function scalarBytes(code: number): number {
  return code <= 0x7f ? 1 : code <= 0x7ff ? 2 : code <= 0xffff ? 3 : 4;
}

export function utf8Length(value: string): number {
  let bytes = 0;
  for (const char of value) bytes += scalarBytes(char.codePointAt(0)!);
  return bytes;
}

/** A UTF-16 unit contributes at most three UTF-8 bytes, even in a pair. */
export function sliceUtf8(value: string, limit: number): string {
  if (value.length * 3 <= limit) return value;
  let bytes = 0;
  for (let index = 0; index < value.length;) {
    const code = value.codePointAt(index)!;
    bytes += scalarBytes(code);
    if (bytes > limit) return value.slice(0, index);
    index += code > 0xffff ? 2 : 1;
  }
  return value;
}

/** Parse one Markdown fragment into inert runs. Each fragment is parsed once. */
export function markdownRuns(source: string): UiInlineRun[] {
  const runs: UiInlineRun[] = [];
  const input = sliceUtf8(source, BODY_LIMIT);
  const push = (run: UiInlineRun): void => {
    for (let offset = 0; offset < run.text.length; ) {
      const value = sliceUtf8(run.text.slice(offset), TEXT_LIMIT);
      if (!value) break;
      runs.push({ ...run, text: value });
      offset += value.length;
    }
  };
  const pattern = /(\*\*([^*]+)\*\*|\*([^*]+)\*|`([^`]+)`)/g;
  let cursor = 0;
  for (const match of input.matchAll(pattern)) {
    const start = match.index ?? 0;
    if (start > cursor) push({ text: input.slice(cursor, start) });
    const value = match[2] ?? match[3] ?? match[4] ?? match[0];
    push({
      text: value,
      ...(match[2] ? { fontWeight: 700 } : {}),
      ...(match[3] ? { fontStyle: "italic" } : {}),
      ...(match[4] ? { fontFamily: "mono" } : {}),
    } as UiInlineRun);
    cursor = start + match[0].length;
  }
  if (cursor < input.length || !runs.length) push({ text: input.slice(cursor) || " " });
  if (runs.length <= FRAGMENT_LIMIT) return runs;
  // Keep all source text when syntax creates more runs than the wire allows.
  // The tail loses marks only after the bounded prefix; it never disappears.
  const prefix = runs.slice(0, FRAGMENT_LIMIT - 2);
  const tail = runs.slice(FRAGMENT_LIMIT - 2).map((run) => run.text).join("");
  for (let offset = 0; offset < tail.length; ) {
    const value = sliceUtf8(tail.slice(offset), TEXT_LIMIT);
    if (!value) break;
    prefix.push({ text: value });
    offset += value.length;
  }
  return prefix.slice(0, FRAGMENT_LIMIT);
}

export function fragmentText(fragment: WritingFragment): string {
  return typeof fragment.text === "string" ? fragment.text : "";
}

function fragmentRuns(fragment: WritingFragment): UiInlineRun[] {
  const style = fragment.style;
  if (!style) return markdownRuns(fragmentText(fragment));
  // Native committed text is Markdown. Parse each fragment independently,
  // then apply its frozen defaults; marks never cross an append boundary.
  const source = fragmentText(fragment);
  const base = {
    ...(style.color ? { color: style.color } : {}),
    ...(style.font_family ? { fontFamily: style.font_family } : {}),
    ...(style.weight ? { fontWeight: style.weight } : {}),
  };
  return markdownRuns(source).map((run) => ({ ...base, ...run,
    color: run.color ?? base.color, fontFamily: run.fontFamily ?? base.fontFamily,
    fontWeight: run.fontWeight ?? base.fontWeight,
  }));
}

function clipFragment(fragment: WritingFragment, limit: number): WritingFragment | undefined {
  if (limit <= 0) return undefined;
  const value = sliceUtf8(fragment.text, limit);
  return value ? { ...fragment, text: value } : undefined;
}

/** Normalize committed fragments without discarding an over-budget prefix. */
function fragmentList(raw: unknown): WritingFragment[] {
  if (!Array.isArray(raw)) return [];
  const out: WritingFragment[] = [];
  let bytes = 0;
  const count = Math.min(raw.length, FRAGMENT_LIMIT);
  for (let index = 0; index < count; index++) {
    const value = raw[index];
    if (!value || typeof value !== "object" || Array.isArray(value)) continue;
    const fragment = value as WritingFragment;
    const length = utf8Length(fragmentText(fragment));
    if (!length) continue;
    const keep = Math.min(length, BODY_LIMIT - bytes);
    const clipped = keep === length ? fragment : clipFragment(fragment, keep);
    if (clipped) out.push(clipped);
    bytes += keep;
    if (bytes >= BODY_LIMIT) break;
  }
  return out;
}

export interface FlowingText {
  nodes: UiNode[];
  truncated: boolean;
}

/** Parse fragments independently, then flow their safe runs into bounded nodes. */
export function flowingText(id: string, fragments: WritingFragment[], classes: string[], nodeLimit = NODE_LIMIT): FlowingText {
  const runs = fragments.flatMap(fragmentRuns);
  const out: UiNode[] = [];
  let chunk: UiInlineRun[] = [];
  let bytes = 0;
  let truncated = false;
  const maxNodes = Math.max(1, Math.floor(nodeLimit));
  const flush = (): void => {
    if (!chunk.length) return;
    if (out.length >= maxNodes) {
      truncated = true;
      chunk = [];
      bytes = 0;
      return;
    }
    const plain = chunk.map((run) => run.text).join("");
    out.push(text(`${id}/part/${out.length}`, plain, classes, undefined, chunk));
    chunk = [];
    bytes = 0;
  };
  runsLoop: for (const run of runs) {
    if (out.length >= maxNodes) {
      truncated = true;
      break;
    }
    for (let offset = 0; offset < run.text.length; ) {
      const value = sliceUtf8(run.text.slice(offset), NODE_LIMIT);
      if (!value) break;
      const size = utf8Length(value);
      if (bytes + size > NODE_LIMIT || chunk.length >= RUN_LIMIT) {
        flush();
        if (out.length >= maxNodes) {
          truncated = true;
          break runsLoop;
        }
      }
      chunk.push({ ...run, text: value });
      bytes += size;
      offset += value.length;
      if (bytes >= NODE_LIMIT) flush();
    }
  }
  flush();
  return { nodes: out, truncated };
}

/** Keep source Markdown and frozen ink together for the trusted renderer. */
function markdownText(id: string, fragments: WritingFragment[], classes: string[], nodeLimit = NODE_LIMIT): FlowingText {
  const nodes: UiNode[] = [];
  for (const fragment of fragments) {
    const source = fragmentText(fragment);
    for (let offset = 0; offset < source.length; ) {
      if (nodes.length >= Math.max(1, nodeLimit)) return { nodes, truncated: true };
      const chunk = sliceUtf8(source.slice(offset), TEXT_LIMIT);
      if (!chunk) break;
      const style = fragment.style;
      nodes.push({
        ...text(`${id}/part/${nodes.length}`, chunk, classes), markdown: true,
        // theme-lint: allow -- immutable native writer style is pack-authored content.
        ...(style ? { style: {
          ...(style.font_family ? { fontFamily: style.font_family } : {}),
          ...(style.color ? { color: style.color } : {}),
          ...(style.weight ? { fontWeight: style.weight } : {}),
        } } : {}),
      });
      offset += chunk.length;
    }
  }
  return { nodes, truncated: false };
}

function nodeCount(nodes: UiNode[]): number {
  return nodes.reduce((total, node) => total + 1 + nodeCount(node.children ?? []), 0);
}

function tableProjection(id: string, source: ReturnType<typeof parseWritingMarkup>): UiNode[] | undefined {
  if (!source) return undefined;
  const tableId = `${id}/table`;
  const rows = source.rows.map((row, rowIndex) => row.map((value, columnIndex) =>
    text(`${tableId}/${rowIndex}/${columnIndex}/text`, value, ["writing-markup-cell-text"]),
  ));
  const table = Table(
    tableId,
    source.columns.map((_, index) => index === 0
      ? { min: 56, max: "2fr" }
      : { min: 32, max: "1fr" }),
    rows,
    { header: source.columns },
  );
  const columnCount = source.columns.length;
  const children = table.children?.map((cell, index) => ({
    ...cell,
    class: [
      ...(cell.class ?? []),
      "writing-markup-cell",
      ...(index < columnCount
        ? ["writing-markup-header-cell"]
        : (index - columnCount) % columnCount === 0 ? ["writing-markup-row-label"] : []),
    ],
  }));
  const normalizedTable: UiNode = {
    ...table,
    class: [...(table.class ?? []), "writing-markup-table"],
    ...(children ? { children } : {}),
  };
  return [
    text(`${id}/heading`, source.heading, ["writing-markup-heading"]),
    text(`${id}/caption`, source.caption, ["writing-markup-caption"]),
    normalizedTable,
    ...source.paragraphs.map((paragraph, index) =>
      text(`${id}/paragraph/${index}`, paragraph, ["writing-markup-paragraph"]),
    ),
  ];
}

/** Render recognized fragments in one bounded content flow, or signal the text path. */
export function writingMarkupNodes(
  id: string,
  fragments: WritingFragment[],
  classes: string[],
  maxNodes = MARKUP_CHILD_LIMIT,
): UiNode[] | undefined {
  const boundedNodes = Math.max(1, Math.floor(maxNodes));
  const projections = fragments.map((fragment, index) =>
    tableProjection(`${id}/markup/${index}`, parseWritingMarkup(fragmentText(fragment))),
  );
  if (!projections.some((projection) => projection !== undefined)) return undefined;

  const fragmentsWithFallback = fragments.map((fragment, index) => {
    const projection = projections[index];
    const fallback = markdownText(`${id}/fragment/${index}`, [fragment], classes, boundedNodes);
    return { projection, fallback: fallback.nodes, fallbackTruncated: fallback.truncated };
  });

  // Start by reserving every fragment's complete inert rendering. Replacing
  // one with a table spends only its exact recursive node delta; later notes,
  // unsupported fragments and the caller's truncation slot remain budgeted.
  if (fragmentsWithFallback.some((fragment) => fragment.fallbackTruncated)) return undefined;
  let used = fragmentsWithFallback.reduce((total, fragment) => total + nodeCount(fragment.fallback), 0);
  if (used + 1 > boundedNodes) return undefined;

  let projectedCount = 0;
  for (const fragment of fragmentsWithFallback) {
    if (!fragment.projection) continue;
    const fallbackNodes = nodeCount(fragment.fallback);
    const projectionNodes = nodeCount(fragment.projection);
    const next = used - fallbackNodes + projectionNodes + (projectedCount === 0 ? 1 : 0);
    if (next > boundedNodes) continue;
    used = next;
    projectedCount++;
    fragment.fallback = fragment.projection;
  }
  if (!projectedCount) return undefined;

  const children = fragmentsWithFallback.flatMap((fragment) => fragment.fallback);
  const flow = Stack(`${id}/markup`, children, {
    dir: "column",
    cls: ["writing-markup-flow"],
  });
  return [flow];
}

/** Undefined leaves the empty sheet's controls and placeholder to its owner. */
export function writingPreview(id: string, raw: unknown): UiNode[] | undefined {
  const bounded = fragmentList(raw);
  if (!bounded.length) return undefined;
  const classes = ["paper-line", "paper-committed"];
  return writingMarkupNodes(id, bounded, classes) ?? markdownText(id, bounded, classes).nodes;
}
