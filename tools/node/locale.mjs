// English engine + pack catalog merge for Node tests, mirroring the client
// catalog loader's bounds, key/template grammar, duplicate-key handling, and
// `engine.*` overlay refusal (the engine's docs/localization/client.md) with
// no DOM client or guest-runtime harness dependency.
import { readFile } from "node:fs/promises";
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const packRoot = resolve(fileURLToPath(new URL("../..", import.meta.url)));

const CATALOG_FILE_BYTES = 256 * 1024;
const CATALOG_ROWS = 4096;
const CATALOG_KEY_BYTES = 128;
const CATALOG_TEMPLATE_BYTES = 4096;
const CATALOG_PLACEHOLDER_RUNS = 32;
const MESSAGE_KEY =
  /^(?:[a-z0-9][a-z0-9_]{1,31}\/[a-z0-9][a-z0-9_]{1,31}:[a-z0-9_.]+|engine\.[a-z0-9_.]+)$/;

const utf8Encoder = new TextEncoder();
const utf8Bytes = (value) => utf8Encoder.encode(value).byteLength;
const isJsonSpace = (ch) => ch === " " || ch === "\n" || ch === "\r" || ch === "\t";

function hasUnpairedSurrogate(value) {
  for (let index = 0; index < value.length; index++) {
    const code = value.charCodeAt(index);
    if (code >= 0xd800 && code <= 0xdbff) {
      const next = value.charCodeAt(index + 1);
      if (next >= 0xdc00 && next <= 0xdfff) {
        index++;
        continue;
      }
      return true;
    }
    if (code >= 0xdc00 && code <= 0xdfff) return true;
  }
  return false;
}

function validTemplate(value) {
  if (
    !value.length ||
    hasUnpairedSurrogate(value) ||
    utf8Bytes(value) > CATALOG_TEMPLATE_BYTES
  ) {
    return false;
  }
  let runs = 0;
  let offset = 0;
  for (;;) {
    const open = value.indexOf("{", offset);
    const close = value.indexOf("}", offset);
    if (close >= 0 && (open < 0 || close < open)) return false;
    if (open < 0) return true;
    const end = value.indexOf("}", open + 1);
    if (end < 0 || !/^[a-z][a-z0-9_]{0,63}$/.test(value.slice(open + 1, end))) {
      return false;
    }
    if (++runs > CATALOG_PLACEHOLDER_RUNS) return false;
    offset = end + 1;
  }
}

function parseCatalogRows(text) {
  const rows = [];
  const skipSpace = (from) => {
    let at = from;
    while (at < text.length && isJsonSpace(text[at] ?? "")) at++;
    return at;
  };
  const stringEnd = (from) => {
    for (let at = from + 1; at < text.length; at++) {
      const ch = text[at];
      if (ch === "\\") {
        at++;
        continue;
      }
      if (ch === '"') return at + 1;
    }
    return undefined;
  };
  const valueEnd = (from) => {
    let depth = 0;
    for (let at = from; at < text.length; at++) {
      const ch = text[at];
      if (ch === '"') {
        const end = stringEnd(at);
        if (end === undefined) return undefined;
        at = end - 1;
      } else if (ch === "{" || ch === "[") {
        depth++;
      } else if (charIsClosing(ch)) {
        if (depth === 0) return at;
        depth--;
      } else if (depth === 0 && ch === ",") {
        return at;
      }
    }
    return undefined;
  };
  let at = skipSpace(0);
  if (text[at++] !== "{") return undefined;
  at = skipSpace(at);
  if (text[at] === "}") {
    return skipSpace(at + 1) === text.length ? rows : undefined;
  }
  for (;;) {
    at = skipSpace(at);
    if (text[at] !== '"') return undefined;
    const keyEnd = stringEnd(at);
    if (keyEnd === undefined) return undefined;
    let key;
    try {
      key = JSON.parse(text.slice(at, keyEnd));
    } catch {
      return undefined;
    }
    if (typeof key !== "string") return undefined;
    at = skipSpace(keyEnd);
    if (text[at++] !== ":") return undefined;
    at = skipSpace(at);
    const end = valueEnd(at);
    if (end === undefined) return undefined;
    const raw = text.slice(at, end).trim();
    if (!raw) return undefined;
    try {
      const rendering = JSON.parse(raw);
      if (rows.length < CATALOG_ROWS) rows.push({ key, rendering });
    } catch {
      return undefined;
    }
    at = skipSpace(end);
    if (text[at] === "}") {
      return skipSpace(at + 1) === text.length ? rows : undefined;
    }
    if (text[at++] !== ",") return undefined;
  }
}

const charIsClosing = (ch) => ch === "}" || ch === "]";

function parseCatalogFile(text) {
  if (utf8Bytes(text) > CATALOG_FILE_BYTES) return undefined;
  const parsedRows = parseCatalogRows(text);
  if (!parsedRows) return undefined;
  const catalog = Object.create(null);
  const seen = new Set();
  for (const { key, rendering } of parsedRows) {
    if (seen.has(key)) continue;
    seen.add(key);
    if (
      utf8Bytes(key) > CATALOG_KEY_BYTES ||
      !MESSAGE_KEY.test(key) ||
      typeof rendering !== "string" ||
      !validTemplate(rendering)
    ) {
      continue;
    }
    catalog[key] = rendering;
  }
  return catalog;
}

function validateMergedCatalog(catalog, catalogLimit) {
  const entries = Object.entries(catalog);
  if (entries.length > CATALOG_ROWS) return false;
  for (const [key, rendering] of entries) {
    if (
      key.length > CATALOG_KEY_BYTES ||
      !MESSAGE_KEY.test(key) ||
      typeof rendering !== "string" ||
      !rendering.length ||
      rendering.length > CATALOG_TEMPLATE_BYTES
    ) {
      return false;
    }
  }
  return JSON.stringify(catalog).length <= catalogLimit;
}

/** Merge the engine's English catalog with the pack's non-`engine.*` words. */
export async function loadEnglishLocale(
  engineRoot = resolve(
    process.argv[2] ?? process.env.LUNATIC_ENGINE ?? join(packRoot, "..", "lunatic"),
  ),
) {
  const [idlText, engineText, packText] = await Promise.all([
    readFile(join(engineRoot, "idl/ui-v1.json"), "utf8"),
    readFile(join(engineRoot, "crates/lunatic-core/locale/en.json"), "utf8"),
    readFile(join(packRoot, "locale/en.json"), "utf8"),
  ]);
  const catalogLimit = JSON.parse(idlText).limits.catalog;
  const merged = Object.create(null);
  const chain = { tag: "en", engine: {}, publisher: {} };
  for (const [owner, text] of [
    ["engine", engineText],
    ["publisher", packText],
  ]) {
    const fetched = parseCatalogFile(text);
    if (!fetched) continue;
    let file = fetched;
    if (owner === "publisher") {
      file = Object.create(null);
      for (const [key, rendering] of Object.entries(fetched)) {
        if (!key.startsWith("engine.")) file[key] = rendering;
      }
    }
    if (!Object.keys(file).length) continue;
    const candidate = structuredClone(chain);
    for (const groups of [candidate.engine, candidate.publisher]) {
      for (const words of Object.values(groups)) {
        for (const key of Object.keys(file)) delete words[key];
      }
    }
    candidate[owner].requested = { ...candidate[owner].requested, ...file };
    const next = Object.assign(Object.create(null), merged, file);
    const envelope = JSON.stringify(candidate);
    if (
      utf8Bytes(envelope) > CATALOG_FILE_BYTES ||
      envelope.length > catalogLimit ||
      !validateMergedCatalog(next, catalogLimit)
    ) {
      continue;
    }
    Object.assign(chain, candidate);
    Object.assign(merged, file);
  }
  return { tag: "en", catalog: merged };
}
