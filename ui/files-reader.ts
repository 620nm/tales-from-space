import { Bitmap, Stack, t, type StyleProps, type UiNode } from "@lunatic/ui";
import { tfs } from "./strings";
import { icon, panel, press, some, text, type Command } from "./view";
import { flowingText, markdownRuns, sliceUtf8, utf8Length, writingMarkupNodes } from "./writing-text";
import type { FileFragment, FileReaderOutput } from "./document-model";

const BODY_LIMIT = 65536;
// Ceiling per reader; the caller passes what the tree has left
// (docs/pack-ui/components.md budgets).
export const READER_NODES = 384;
const TEXT_LIMIT = 4096;

/** File readers; unsupported or invalid records use the editor. */
export function fileReader(id: string, ext: string, body: string, limit = READER_NODES, fragments?: FileFragment[], readerOutput?: FileReaderOutput): UiNode[] | undefined {
  const NODE_LIMIT = Math.max(2, Math.min(READER_NODES, limit));
  if (ext === "HC") return strangeDiskReader(id, readerOutput);
  if (ext === "atmo") return atmosphere(id, body);
  if (ext === "rd") return researchDiskReader(id, body, NODE_LIMIT);
  if (ext !== "md" && ext !== "pem") return undefined;
  if (ext === "md" && fragments?.length) return committedReader(id, fragments, NODE_LIMIT);
  const nodes: UiNode[] = [];
  if (ext === "pem")
    nodes.push(text(`${id}/access`, tfs("ui.files.reader.access"), undefined, { fontWeight: 700 }));
  let fenced = false;
  let consumed = 0;
  const source = body.slice(0, BODY_LIMIT);
  let start = 0;
  while (start <= source.length) {
    if (nodes.length >= NODE_LIMIT - 1) break;
    const newline = source.indexOf("\n", start);
    const hasNewline = newline >= 0;
    const end = hasNewline ? newline : source.length;
    const line = source.slice(start, end);
    consumed += line.length + 1;
    if (ext === "md" && /^\s*(```|~~~)/.test(line)) {
      fenced = !fenced;
    } else {
      const heading = ext === "md" && !fenced ? /^(#{1,6})\s+(.*)$/.exec(line) : null;
      const quote = ext === "md" && !fenced && /^>\s?/.test(line);
      const value = heading ? heading[2]! : quote ? line.replace(/^>\s?/, "") : line;
      const cls = ["reader-line", ...(fenced || ext === "pem" ? ["mono"] : []), ...(heading ? ["reader-head"] : []), ...(quote ? ["reader-quote"] : [])];
      // theme-lint: allow — a heading's size follows its level.
      const style: StyleProps | undefined = heading ? { fontSize: Math.max(12, 22 - heading[1]!.length * 2) } : undefined;
      for (let offset = 0; offset < Math.max(1, value.length); offset += TEXT_LIMIT) {
        if (nodes.length >= NODE_LIMIT - 1) {
          consumed -= value.length - offset;
          break;
        }
        const chunk = value.slice(offset, offset + TEXT_LIMIT);
        const runs = ext === "md" && !fenced ? markdownRuns(chunk) : undefined;
        nodes.push(text(`${id}/line/${nodes.length}`, runs?.map((run) => run.text).join("") ?? chunk, cls, style, runs));
      }
    }

    if (nodes.length >= NODE_LIMIT - 1 || !hasNewline) break;
    start = newline + 1;
  }
  if (body.length > BODY_LIMIT || consumed < body.length) {
    const lines = remainingLineCount(body, Math.min(consumed, BODY_LIMIT));
    nodes.push(text(`${id}/truncated`, tfs("ui.files.reader.truncated", { lines })));
  }
  return nodes;
}

function remainingLineCount(body: string, start: number): number {
  let lines = 1;
  for (let newline = body.indexOf("\n", start); newline >= 0; newline = body.indexOf("\n", newline + 1))
    lines++;
  if (start < body.length && body.charCodeAt(body.length - 1) === 10) lines--;
  return lines;
}

function strangeDiskReader(id: string, readerOutput?: FileReaderOutput): UiNode[] | undefined {
  if (!readerOutput || !validBitmap(readerOutput)) return undefined;
  return [Bitmap({
    id: `${id}/picture`,
    width: readerOutput.width,
    height: readerOutput.height,
    palette: readerOutput.palette,
    pixels: readerOutput.pixels,
    class: ["reader-bitmap"],
    style: {
      width: readerOutput.width * 4,
      height: "auto",
      maxWidth: "100%",
    },
  })];
}

export function validBitmap(bitmap: FileReaderOutput): boolean {
  const pixels = bitmap.width * bitmap.height;
  if (!(Number.isInteger(bitmap.width) && bitmap.width > 0 && bitmap.width <= 128 &&
    Number.isInteger(bitmap.height) && bitmap.height > 0 && bitmap.height <= 128 &&
    pixels <= 16384 && Array.isArray(bitmap.palette) && bitmap.palette.length > 0 && bitmap.palette.length <= 16 &&
    bitmap.palette.every((color) => typeof color === "string" && /^#[0-9a-fA-F]{6}$/.test(color)) &&
    typeof bitmap.pixels === "string" && bitmap.pixels.length === pixels)) return false;
  for (let offset = 0; offset < bitmap.pixels.length; offset++) {
    const index = Number.parseInt(bitmap.pixels.charAt(offset), 16);
    if (!Number.isInteger(index) || index >= bitmap.palette.length) return false;
  }
  return true;
}

function committedReader(id: string, fragments: FileFragment[], limit: number): UiNode[] {
  const bounded: { text: string; style?: FileFragment["style"] }[] = [];
  let bytes = 0;
  let omitted = fragments.length > 64;
  for (const fragment of fragments.slice(0, 64)) {
    if (!fragment || typeof fragment.text !== "string") continue;
    const remaining = BODY_LIMIT - bytes;
    if (remaining <= 0) { omitted = true; break; }
    const textValue = sliceUtf8(fragment.text, Math.min(TEXT_LIMIT, remaining));
    if (!textValue) continue;
    bytes += utf8Length(textValue);
    bounded.push({ text: textValue, style: fragment.style });
    if (textValue.length < fragment.text.length || utf8Length(textValue) < utf8Length(fragment.text)) {
      omitted = true;
      break;
    }
  }
  // Keep the established inline flow for ordinary Markdown. A recognized
  // native fragment uses the same bounded projection as paper previews.
  const markup = writingMarkupNodes(id, bounded, ["reader-inline"], Math.max(1, limit - 2));
  let nodes: UiNode[];
  let flowTruncated = false;
  if (markup) {
    nodes = [panel(`${id}/flow`, markup, { cls: ["reader-flow"] })];
  } else {
    // The wrapper is one block in the reader column; its children remain
    // inline so a node-size boundary cannot introduce a visual line break.
    const flow = flowingText(id, bounded, ["reader-inline"], Math.max(1, limit - 2));
    nodes = flow.nodes.length ? [panel(`${id}/flow`, flow.nodes, { cls: ["reader-flow"] })] : [];
    flowTruncated = flow.truncated;
  }
  if (omitted || flowTruncated)
    nodes.push(text(`${id}/truncated`, tfs("ui.files.reader.truncated", { lines: 1 })));
  return nodes;
}

function record(value: unknown): value is Record<string, unknown> {
  return !!value && typeof value === "object" && !Array.isArray(value);
}

function nonnegative(value: unknown): value is number {
  return typeof value === "number" && Number.isFinite(value) && value >= 0;
}

export interface AtmosphereRecord {
  title?: string;
  temperature_k: number;
  pressure_kpa: number;
  gases: { id: string; moles: number }[];
}

export function parseAtmosphere(body: string): AtmosphereRecord | undefined {
  if (!body.trim() || body.length > BODY_LIMIT) return undefined;
  let data: unknown;
  try { data = JSON.parse(body); } catch { return undefined; }
  if (!record(data) || data.version !== 1 ||
      Object.keys(data).some((key) => !["version", "title", "temperature_k", "pressure_kpa", "gases"].includes(key)) ||
      (data.title !== undefined && (typeof data.title !== "string" || data.title.length > 160)) ||
      !nonnegative(data.temperature_k) || !nonnegative(data.pressure_kpa) ||
      !Array.isArray(data.gases) || data.gases.length > 32) return undefined;
  const gases: { id: string; moles: number }[] = [];
  const seen = new Set<string>();
  for (const gas of data.gases) {
    if (!record(gas) || Object.keys(gas).some((key) => !["id", "moles"].includes(key)) ||
        typeof gas.id !== "string" || !gas.id.trim() || gas.id.length > 80 ||
        !nonnegative(gas.moles) || seen.has(gas.id)) return undefined;
    seen.add(gas.id);
    gases.push({ id: gas.id, moles: gas.moles });
  }
  return {
    ...(data.title !== undefined ? { title: data.title } : {}),
    temperature_k: data.temperature_k,
    pressure_kpa: data.pressure_kpa,
    gases,
  };
}

function atmosphere(id: string, body: string): UiNode[] | undefined {
  const data = parseAtmosphere(body);
  if (!data) return undefined;
  return [
    text(`${id}/title`, data.title || tfs("ui.files.reader.atmo"), undefined, { fontWeight: 700 }),
    text(`${id}/temperature`, tfs("ui.files.reader.temperature", { value: data.temperature_k })),
    text(`${id}/pressure`, tfs("ui.files.reader.pressure", { value: data.pressure_kpa })),
    ...data.gases.map((gas, index) => text(`${id}/gas/${index}`, tfs("ui.files.reader.gas", gas))),
  ];
}

export interface ResearchDiskEntry {
  kind: "node";
  id: string;
  rank: number;
}

export interface ResearchDiskUnrecognized {
  kind: "unrecognized";
  line: string;
}

export type ResearchDiskRow = ResearchDiskEntry | ResearchDiskUnrecognized;

export interface ResearchDiskRecord {
  version: number;
  rows: ResearchDiskRow[];
}

const RD_HEADER = "RD1";
const RD_NODE_LINE = /^([a-z0-9_]{1,64})(?::([1-9][0-9]*))?$/;
const RD_MAX_RANK = 65535;
const RD_LINE_CLAMP = 64;

function sanitizeRdLine(raw: string): string {
  const cleaned = raw.replace(/[\x00-\x1f\x7f]/g, " ").trim();
  if (!cleaned) return "?";
  return cleaned.length > RD_LINE_CLAMP ? cleaned.slice(0, RD_LINE_CLAMP) : cleaned;
}

function hasResearchNodeName(id: string): boolean {
  const locale = (globalThis as {
    __lunaticLocale?: { readonly catalog?: Readonly<Record<string, string>> };
  }).__lunaticLocale;
  const catalog = locale?.catalog;
  return catalog != null && Object.hasOwn(catalog, `lunatic/tfs:research.node.${id}.name`);
}

/** Parse one `.rd` station research backup (`RD1` header + `node[:rank]` lines). */
export function parseResearchDisk(body: string): ResearchDiskRecord | undefined {
  if (!body || body.length > BODY_LIMIT) return undefined;
  const firstNl = body.indexOf("\n");
  const rawHeader = firstNl >= 0 ? body.slice(0, firstNl) : body;
  const header = rawHeader.endsWith("\r") ? rawHeader.slice(0, -1) : rawHeader;
  if (header !== RD_HEADER) return undefined;
  const rows: ResearchDiskRow[] = [];
  if (firstNl < 0) return { version: 1, rows };
  let start = firstNl + 1;
  while (start < body.length) {
    const nl = body.indexOf("\n", start);
    const end = nl >= 0 ? nl : body.length;
    const raw = body.slice(start, end);
    const line = raw.endsWith("\r") ? raw.slice(0, -1) : raw;
    if (line.length > 0) {
      const match = RD_NODE_LINE.exec(line);
      if (match) {
        const nodeId = match[1]!;
        const rank = match[2] ? Number.parseInt(match[2], 10) : 1;
        if (Number.isInteger(rank) && rank >= 1 && rank <= RD_MAX_RANK) {
          rows.push({ kind: "node", id: nodeId, rank });
        } else {
          rows.push({ kind: "unrecognized", line: sanitizeRdLine(line) });
        }
      } else {
        rows.push({ kind: "unrecognized", line: sanitizeRdLine(line) });
      }
    }
    if (nl < 0) break;
    start = nl + 1;
  }
  return { version: 1, rows };
}

/** Read-only view for `.rd` station research backups: never falls back to editable text. */
export function researchDiskReader(id: string, body: string, limit = READER_NODES): UiNode[] {
  const NODE_LIMIT = Math.max(2, Math.min(READER_NODES, limit));
  const parsed = parseResearchDisk(body);
  if (!parsed) {
    return [text(`${id}/invalid`, tfs("research.disk.preview_invalid"), ["hint"])];
  }
  const nodes: UiNode[] = [
    text(`${id}/heading`, tfs("research.disk.preview_heading"), ["reader-line", "reader-head"]),
  ];
  if (!parsed.rows.length) {
    nodes.push(text(`${id}/empty`, tfs("research.disk.preview_empty"), ["hint"]));
    return nodes;
  }
  for (let index = 0; index < parsed.rows.length; index++) {
    if (nodes.length >= NODE_LIMIT - 1 && index < parsed.rows.length - 1) {
      nodes.push(text(`${id}/truncated`, tfs("ui.files.reader.truncated", { lines: parsed.rows.length - index })));
      break;
    }
    const row = parsed.rows[index]!;
    if (row.kind === "node" && hasResearchNodeName(row.id)) {
      const name = tfs(`research.node.${row.id}.name`);
      const label = row.rank > 1 ? tfs("research.disk.preview_node_rank", { name, rank: row.rank }) : name;
      nodes.push(text(`${id}/row/${index}`, label, ["reader-line"]));
    } else {
      const raw = row.kind === "unrecognized"
        ? row.line
        : (row.rank > 1 ? `${row.id}:${row.rank}` : row.id);
      nodes.push(text(`${id}/row/${index}`, tfs("research.disk.preview_unrecognized", { line: raw }), ["reader-line", "hint"]));
    }
  }
  return nodes;
}

export interface AppManifestRecord {
  app: string;
  service: string;
  target_mac?: string;
  label_key?: string;
}

export interface AppReaderOpts {
  name: string;
  store: string;
  sprite?: string;
  labelKey?: string;
  active: boolean;
  launchId: string;
  launch?: () => Command;
}

/** Parse one `.app` manifest (`key=value` lines); returns undefined if required keys are missing. */
export function parseAppManifest(body: string): AppManifestRecord | undefined {
  if (!body.trim() || body.length > BODY_LIMIT) return undefined;
  let app: string | undefined;
  let service: string | undefined;
  let targetMac: string | undefined;
  let labelKey: string | undefined;
  for (const rawLine of body.split(/\r?\n/)) {
    const eq = rawLine.indexOf("=");
    if (eq <= 0) continue;
    const key = rawLine.slice(0, eq).trim();
    const value = rawLine.slice(eq + 1).trim();
    if (!value) continue;
    if (key === "app") app = value;
    else if (key === "service") service = value;
    else if (key === "target_mac") targetMac = value;
    else if (key === "label_key") labelKey = value;
  }
  if (!app || !service) return undefined;
  return {
    app,
    service,
    ...(targetMac ? { target_mac: targetMac } : {}),
    ...(labelKey ? { label_key: labelKey } : {}),
  };
}

/** Read-only view for `.app` application packages: never falls back to editable text. */
export function appFileReader(id: string, body: string, opts: AppReaderOpts): UiNode[] {
  const manifest = parseAppManifest(body);
  if (!manifest) {
    return [text(`${id}/invalid`, tfs("ui.files.reader.app_invalid"), ["hint"])];
  }
  const key = opts.labelKey ?? manifest.label_key;
  const caption = key ? t(key) : opts.name;
  const canLaunch = opts.store === "host" && opts.launch !== undefined;
  return [
    Stack(`${id}/card`, some(
      Stack(`${id}/head`, [
        icon(`${id}/icon`, opts.sprite ?? "file_disl", caption),
        text(`${id}/title`, caption, ["titlebar-title"]),
      ], { gap: 8, align: "center" }),
      text(`${id}/service`, tfs("ui.files.reader.app_service", { service: manifest.service }), ["hint"]),
      manifest.target_mac
        ? text(`${id}/target`, tfs("ui.files.reader.app_target", { target: manifest.target_mac }), ["hint"])
        : null,
      canLaunch && opts.launch
        ? press(opts.launchId, tfs("ui.desktop.launch_app"), opts.launch(), {
            variant: "primary",
            disabled: !opts.active,
          })
        : text(`${id}/copy-hint`, tfs("ui.files.reader.app_copy_to_launch"), ["hint"]),
    ), { dir: "column", gap: 8, align: "start" }),
  ];
}
