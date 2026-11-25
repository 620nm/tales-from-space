// Read the engine's merged English viewer catalog (`xtask pack-locale`) so
// Node tests share the exact bounds, precedence, and `origins` rungs of the
// live client without re-implementing catalog admission in JavaScript.
import { execFile } from "node:child_process";
import { existsSync } from "node:fs";
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { promisify } from "node:util";

const execFileAsync = promisify(execFile);
const packRoot = resolve(fileURLToPath(new URL("../..", import.meta.url)));
const cache = new Map();

function projectGuestLocale(locale) {
  const catalog = Object.create(null);
  const origins = Object.create(null);
  for (const [owner, groups] of Object.entries({ engine: locale.engine, publisher: locale.publisher })) {
    for (const [rung, words] of Object.entries(groups)) {
      const origin = Object.freeze({ owner, rung });
      for (const [key, text] of Object.entries(words)) {
        catalog[key] = text;
        origins[key] = origin;
      }
    }
  }
  return { tag: locale.tag, catalog, origins, locale };
}

/** Load the merged English engine + pack viewer catalog via `xtask pack-locale`. */
export function loadEnglishLocale(
  engineRoot = resolve(
    process.argv[2] ?? process.env.LUNATIC_ENGINE ?? join(packRoot, "..", "lunatic"),
  ),
) {
  const root = resolve(engineRoot);
  let pending = cache.get(root);
  if (!pending) {
    const bin = join(root, "target/debug", process.platform === "win32" ? "xtask.exe" : "xtask");
    if (!existsSync(bin)) {
      return Promise.reject(
        Error(
          `${bin} is missing: build it with \`cargo build -p xtask\` in ${root} ` +
            "(the pack gate's `build` lane, `sh tools/check.sh build`)",
        ),
      );
    }
    pending = execFileAsync(bin, ["pack-locale", "--pack", packRoot, "--tag", "en"], {
      maxBuffer: 2 * 1024 * 1024,
    }).then(({ stdout }) => projectGuestLocale(JSON.parse(stdout)));
    cache.set(root, pending);
  }
  return pending;
}
