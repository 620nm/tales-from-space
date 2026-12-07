#!/usr/bin/env node
// Turn `message = "…"` literals under `content/` into catalog keys.
//
// A player-visible sentence spelled in a Luau file is a sentence no
// translator can reach (docs/LOCALIZATION.md). This rewrites each one to
// `sim.msg("lunatic/tfs:<dir>.<file>.<slug>", {})` and writes the English
// it took into `locale/en.json`. Idempotent: a converted file has no
// literal left to take. A sentence the catalog already holds is pointed
// at THAT key rather than minted a second time, so two files saying the
// same thing end up on one key and a rerun cannot re-mint what was
// hoisted by hand (`docs/WORDS.md`). Reads both `locale/` and
// `server_locale/` (rejecting duplicate keys, `engine.*` in `locale/`,
// cross-root key overlap, and placeholder mismatches). `--check` writes
// nothing and fails on any catalog fault, missing key, or message literal.
//
//   node tools/keyed-messages.mjs [--check]
//
// A line whose message is CONCATENATED is reported, never rewritten:
// joining fragments is the thing the rule forbids, so each of those is
// hand-authored as one complete template with placeholders.
import { lstatSync, readdirSync, readFileSync, statSync, writeFileSync } from "node:fs";
import { dirname, join, relative, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const MOD = "lunatic/tfs";
const CHECK = process.argv.includes("--check");
const MAX_PLACEHOLDER_RUNS = 32;
const PLACEHOLDER_RE = /^[a-z][a-z0-9_]{0,63}$/;
const NORMALIZED_TAG_RE = /^[a-z]{1,8}(?:-[a-z0-9]{1,8})*$/;

function isNormalizedTag(tag) {
  return tag !== "index" && tag.length <= 32 && NORMALIZED_TAG_RE.test(tag);
}

/** Parse one flat `{ key: template }` JSON catalog, rejecting duplicate keys. */
function parseFlatCatalog(src, label, errors) {
  const out = Object.create(null);
  let parsed;
  try {
    parsed = JSON.parse(src);
  } catch (err) {
    errors.push(`${label}: invalid JSON (${err.message})`);
    return out;
  }
  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
    errors.push(`${label}: catalog must be a flat JSON object`);
    return out;
  }
  const len = src.length;
  let i = 0;
  const skipWs = () => {
    while (
      i < len &&
      (src[i] === " " || src[i] === "\t" || src[i] === "\n" || src[i] === "\r")
    ) {
      i += 1;
    }
  };
  const readString = () => {
    if (src[i] !== '"') return null;
    const start = i;
    i += 1;
    while (i < len) {
      const ch = src[i];
      if (ch === "\\") {
        i += 2;
        continue;
      }
      if (ch === '"') {
        i += 1;
        return JSON.parse(src.slice(start, i));
      }
      i += 1;
    }
    return null;
  };
  skipWs();
  if (src[i] !== "{") {
    errors.push(`${label}: expected '{'`);
    return out;
  }
  i += 1;
  skipWs();
  if (src[i] !== "}") {
    while (i < len) {
      skipWs();
      const key = readString();
      if (key === null) {
        errors.push(`${label}: expected string key`);
        return out;
      }
      skipWs();
      if (src[i] !== ":") {
        errors.push(`${label}: expected ':' after ${JSON.stringify(key)}`);
        return out;
      }
      i += 1;
      skipWs();
      const value = readString();
      if (value === null) {
        errors.push(`${label}: value for ${JSON.stringify(key)} must be a string`);
        return out;
      }
      if (Object.prototype.hasOwnProperty.call(out, key)) {
        errors.push(`${label}: duplicate key ${JSON.stringify(key)}`);
      } else {
        out[key] = value;
      }
      skipWs();
      if (src[i] === ",") {
        i += 1;
        continue;
      }
      if (src[i] === "}") break;
      errors.push(`${label}: expected ',' or '}' after ${JSON.stringify(key)}`);
      return out;
    }
  }
  return out;
}

/** Validate placeholder syntax (matching lunatic-core) and return sorted signature. */
function placeholderSignature(template, label, key, errors) {
  const names = new Set();
  let runs = 0;
  let rest = template;
  while (true) {
    const open = rest.indexOf("{");
    if (open === -1) {
      if (rest.includes("}")) {
        errors.push(`${label}: ${key} has unopened '}'`);
        return null;
      }
      break;
    }
    if (rest.slice(0, open).includes("}")) {
      errors.push(`${label}: ${key} has unopened '}'`);
      return null;
    }
    const after = rest.slice(open + 1);
    const close = after.indexOf("}");
    if (close === -1) {
      errors.push(`${label}: ${key} has unclosed '{'`);
      return null;
    }
    const name = after.slice(0, close);
    if (!PLACEHOLDER_RE.test(name)) {
      errors.push(`${label}: ${key} has invalid placeholder ${JSON.stringify(name)}`);
      return null;
    }
    names.add(name);
    runs += 1;
    if (runs > MAX_PLACEHOLDER_RUNS) {
      errors.push(`${label}: ${key} exceeds ${MAX_PLACEHOLDER_RUNS} placeholder runs`);
      return null;
    }
    rest = after.slice(close + 1);
  }
  return [...names].sort().join(",");
}

/** Load every `<tag>.json` file under a locale root (legal-empty if absent). */
function loadLocaleDir(dirName, errors) {
  const dir = join(ROOT, dirName);
  const byTag = new Map();
  let dirStat;
  try {
    dirStat = lstatSync(dir);
  } catch (err) {
    if (err && err.code === "ENOENT") return byTag;
    errors.push(`${dirName}: failed to inspect directory (${err.message})`);
    return byTag;
  }
  if (dirStat.isSymbolicLink() || !dirStat.isDirectory()) {
    errors.push(`${dirName}: must be a real directory (symlinks forbidden)`);
    return byTag;
  }
  for (const name of readdirSync(dir).sort()) {
    const fullPath = join(dir, name);
    const rel = `${dirName}/${name}`;
    let entryStat;
    try {
      entryStat = lstatSync(fullPath);
    } catch (err) {
      errors.push(`${rel}: failed to inspect entry (${err.message})`);
      continue;
    }
    if (entryStat.isSymbolicLink()) {
      errors.push(`${rel}: symlinks are forbidden under ${dirName}/`);
      continue;
    }
    if (!name.endsWith(".json")) continue;
    if (!entryStat.isFile()) {
      errors.push(`${rel}: must be a regular file`);
      continue;
    }
    const tag = name.slice(0, -".json".length);
    if (!isNormalizedTag(tag)) {
      errors.push(
        `${rel}: filename stem ${JSON.stringify(tag)} is not a normalized locale tag`,
      );
      continue;
    }
    byTag.set(tag, { rel, entries: parseFlatCatalog(readFileSync(fullPath, "utf8"), rel, errors) });
  }
  return byTag;
}

/** Validate public `locale/` and authority-only `server_locale/` catalogs together. */
function loadAndValidateCatalogs() {
  const errors = [];
  const publicByTag = loadLocaleDir("locale", errors);
  const serverByTag = loadLocaleDir("server_locale", errors);
  const publicKeys = new Map();
  const signatures = new Map();

  for (const { rel, entries } of publicByTag.values()) {
    for (const [key, text] of Object.entries(entries)) {
      if (key.startsWith("engine.")) {
        errors.push(`${rel}: engine.* override ${JSON.stringify(key)} must live in server_locale/`);
      } else if (!key.startsWith(`${MOD}:`)) {
        errors.push(`${rel}: key ${JSON.stringify(key)} must start with ${JSON.stringify(`${MOD}:`)}`);
      }
      if (!publicKeys.has(key)) publicKeys.set(key, rel);
      const sig = placeholderSignature(text, rel, key, errors);
      if (sig === null) continue;
      const prior = signatures.get(key);
      if (prior && prior.sig !== sig) {
        errors.push(`${rel}: ${key} placeholders {${sig}} disagree with ${prior.rel} {${prior.sig}}`);
      } else if (!prior) {
        signatures.set(key, { rel, sig });
      }
    }
  }

  for (const { rel, entries } of serverByTag.values()) {
    for (const [key, text] of Object.entries(entries)) {
      if (!key.startsWith(`${MOD}:`) && !key.startsWith("engine.")) {
        errors.push(
          `${rel}: key ${JSON.stringify(key)} must start with ${JSON.stringify(`${MOD}:`)} or "engine."`,
        );
      }
      const publicSite = publicKeys.get(key);
      if (publicSite) {
        errors.push(`${rel}: key ${JSON.stringify(key)} overlaps with ${publicSite}`);
      }
      const sig = placeholderSignature(text, rel, key, errors);
      if (sig === null) continue;
      const prior = signatures.get(key);
      if (prior && prior.sig !== sig) {
        errors.push(`${rel}: ${key} placeholders {${sig}} disagree with ${prior.rel} {${prior.sig}}`);
      } else if (!prior) {
        signatures.set(key, { rel, sig });
      }
    }
  }

  return {
    errors,
    publicEn: publicByTag.get("en")?.entries ?? Object.create(null),
    serverEn: serverByTag.get("en")?.entries ?? Object.create(null),
  };
}

/** Every `.luau` file under `content/`, in a stable order. */
function sources(dir) {
  const out = [];
  for (const name of readdirSync(dir).sort()) {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) out.push(...sources(path));
    else if (name.endsWith(".luau")) out.push(path);
  }
  return out;
}

/** `content/items/crowbar.luau` -> `items.crowbar`. */
function scope(path) {
  const parts = relative(join(ROOT, "content"), path).replace(/\.luau$/, "");
  return parts.split("/").join(".").toLowerCase();
}

/** A key segment out of what the sentence says: five words at most, so a
 *  reader of `locale/en.json` can find the line it renders. */
function slug(text) {
  const words = text
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, " ")
    .trim()
    .split(" ")
    .filter(Boolean)
    .slice(0, 5);
  return words.join("_") || "line";
}

// `message = "…"`, with the rest of the line kept so a concatenation can
// be told from a finished sentence.
const LITERAL = /message = "((?:[^"\\]|\\.)*)"([^\n]*)/g;

// Only what a send CARRIES. The same field name is a prototype's own
// data elsewhere — a vessel gesture's key, a `failure` line the engine
// draws itself — and neither is a sentence this rewrite owns.
const SENT = /sim\.message\.(?:send|broadcast)\(\{[^)]*$/;

// A keyed call is longer than the sentence it replaced, and a wrapped
// send reads better than one running off the screen. Only the shape the
// rewrite makes long is touched: one `sim.message.send`/`broadcast` whose
// whole table fits on its own line.
const CALL = /^(\s*)(sim\.message\.(?:send|broadcast))\(\{ (.*) \}\)(,?)$/;

/** Top-level commas of one inline table, ignoring nested calls. */
function fields(body) {
  const out = [];
  let depth = 0;
  let start = 0;
  let quoted = false;
  for (let i = 0; i < body.length; i += 1) {
    const c = body[i];
    if (quoted) {
      if (c === "\\") i += 1;
      else if (c === '"') quoted = false;
      continue;
    }
    if (c === '"') quoted = true;
    else if (c === "(" || c === "{" || c === "[") depth += 1;
    else if (c === ")" || c === "}" || c === "]") depth -= 1;
    else if (c === "," && depth === 0) {
      out.push(body.slice(start, i).trim());
      start = i + 1;
    }
  }
  out.push(body.slice(start).trim());
  return out;
}

function wrap(src) {
  return src
    .split("\n")
    .flatMap((line) => {
      if (line.length <= 100) return [line];
      const found = CALL.exec(line);
      if (!found) return [line];
      const [, pad, call, body, tail] = found;
      return [
        `${pad}${call}({`,
        ...fields(body).map((field) => `${pad}    ${field},`),
        `${pad}})${tail}`,
      ];
    })
    .join("\n");
}

const { errors: catalogErrors, publicEn: catalog, serverEn } = loadAndValidateCatalogs();
if (catalogErrors.length) {
  console.error(`locale catalog check failed:\n  ${catalogErrors.join("\n  ")}`);
  process.exit(1);
}
const files = sources(join(ROOT, "content"));

// Every key a rewrite may hand back: one a send already minted, and the
// `lib.` sentences hoisted by hand where two files say one thing. A
// `module.` or `ui.` key that happens to read the same is a PANEL's
// word, not this sentence, and is never reused.
const scopes = new Set(files.map(scope));
const shared = (key) => {
  if (!key.startsWith(`${MOD}:`)) return false;
  const area = key.slice(MOD.length + 1);
  return area.startsWith("lib.") || [...scopes].some((s) => area.startsWith(`${s}.`));
};
const minted = new Map();
for (const source of [catalog, serverEn]) {
  for (const [key, text] of Object.entries(source))
    if (shared(key) && !minted.has(text)) minted.set(text, key);
}

const SIM_MSG_KEY = /sim\.msg\(\s*"([^"]+)"\s*,/g;
const joined = [];
const missingKeys = [];
let rewritten = 0;
let reused = 0;

for (const path of files) {
  const src = readFileSync(path, "utf8");
  if (CHECK) {
    for (const match of src.matchAll(SIM_MSG_KEY)) {
      const key = match[1];
      if (!key.startsWith(`${MOD}:`)) continue;
      if (
        !Object.prototype.hasOwnProperty.call(catalog, key) &&
        !Object.prototype.hasOwnProperty.call(serverEn, key)
      ) {
        const line = src.slice(0, match.index).split("\n").length;
        missingKeys.push(`${relative(ROOT, path)}:${line} (${key})`);
      }
    }
  }
  const taken = new Map();
  let changed = false;
  const out = src.replace(LITERAL, (whole, text, tail, at) => {
    if (!SENT.test(src.slice(0, at))) return whole;
    const line = src.slice(0, at).split("\n").length;
    if (tail.trimStart().startsWith("..")) {
      joined.push(`${relative(ROOT, path)}:${line}`);
      return whole;
    }
    if (CHECK) {
      joined.push(`${relative(ROOT, path)}:${line}`);
      return whole;
    }
    const english = text.replace(/\\"/g, '"');
    changed = true;
    rewritten += 1;
    const already = minted.get(english);
    if (already) {
      reused += 1;
      return `message = sim.msg("${already}", {})${tail}`;
    }
    const stem = slug(text);
    let count = taken.get(stem) ?? 0;
    let key;
    do {
      count += 1;
      key = `${MOD}:${scope(path)}.${stem}${count > 1 ? `_${count}` : ""}`;
    } while (
      Object.prototype.hasOwnProperty.call(catalog, key) ||
      Object.prototype.hasOwnProperty.call(serverEn, key)
    );
    taken.set(stem, count);
    catalog[key] = english;
    minted.set(english, key);
    return `message = sim.msg("${key}", {})${tail}`;
  });
  if (changed) writeFileSync(path, wrap(out));
}

if (CHECK) {
  if (joined.length || missingKeys.length) {
    if (joined.length) {
      console.error(
        `a player-visible sentence is spelled in Luau, not in locale/:\n  ${joined.join("\n  ")}`,
      );
    }
    if (missingKeys.length) {
      console.error(
        `sim.msg references a key absent from locale/en.json and server_locale/en.json:\n  ${missingKeys.join("\n  ")}`,
      );
    }
    process.exit(1);
  }
  console.log("no message literal under content/; locale/ and server_locale/ catalogs valid");
} else {
  writeFileSync(
    join(ROOT, "locale/en.json"),
    `${JSON.stringify(catalog, null, 2)}\n`,
  );
  console.log(
    `${rewritten} keyed (${reused} onto a key that already said it), ${joined.length} concatenated by hand:`,
  );
  for (const where of joined) console.log(`  ${where}`);
}
