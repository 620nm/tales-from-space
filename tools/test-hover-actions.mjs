import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { test } from "node:test";
import { assertLabelOutcomes } from "./node/sdk-preamble.mjs";

const engine = process.argv[2] ?? process.env.LUNATIC_ENGINE;
if (!engine) throw new Error("Set LUNATIC_ENGINE or pass the absolute engine checkout path.");
const { build } = await import(pathToFileURL(resolve(engine, "pack-ui/node_modules/esbuild/lib/main.js")));
const result = await build({
  stdin: {
    contents: "export { renderLabel } from './labels'; export { tfs } from './strings';",
    resolveDir: fileURLToPath(new URL("../ui", import.meta.url)),
    loader: "ts",
  },
  alias: { "@lunatic/ui": resolve(engine, "pack-ui/sdk/index.ts") },
  bundle: true, format: "esm", platform: "node", write: false,
});
const { renderLabel, tfs } = await import(
  `data:text/javascript;base64,${Buffer.from(result.outputFiles[0].text).toString("base64")}`,
);
const plainLabel = (plain) => ({ plain });
const packLabel = (pack, args = []) => ({ keyed: { reference: { pack }, args } });

function withLocale(locale, run) {
  const previous = globalThis.__lunaticLocale;
  if (locale === undefined) delete globalThis.__lunaticLocale;
  else globalThis.__lunaticLocale = locale;
  try { return run(); }
  finally { globalThis.__lunaticLocale = previous; }
}

test("typed keys resolve while key-shaped plain words stay literal and missing locale records refusals", () => {
  const key = "lunatic/tfs:ui.look.examine";
  assert.equal(renderLabel(plainLabel(key)), key);
  assert.equal(renderLabel(packLabel(key)), globalThis.__lunaticLocale.catalog[key]);
  assertLabelOutcomes([]);

  const missing = withLocale(undefined, () => [
    renderLabel(packLabel(key)),
    tfs("ui.key.primary"),
  ]);
  assert.deepEqual(missing, ["", ""]);
  assertLabelOutcomes([
    { lookup: { s: 0, r: 0, h: null } },
    "unproved_key",
    { lookup: { s: 0, r: 0, h: null } },
    "unproved_key",
  ]);
});

test("representative catalogs preserve variables and fall back to English", async () => {
  const catalog = async (tag) => JSON.parse(await readFile(new URL(`../locale/${tag}.json`, import.meta.url)));
  const en = globalThis.__lunaticLocale.catalog;
  for (const tag of ["zh-hans", "sr-cyrl", "sr-latn"]) {
    const partial = await catalog(tag), merged = { ...en, ...partial };
    for (const [key, value] of Object.entries(partial)) {
      if (en[key]) {
        assert.deepEqual(
          [...value.matchAll(/\{([^}]+)\}/g)].map((m) => m[1]).sort(),
          [...en[key].matchAll(/\{([^}]+)\}/g)].map((m) => m[1]).sort(),
          `${tag}: ${key}`,
        );
      }
    }
    assert.notEqual(merged["lunatic/tfs:ui.look.examine"], en["lunatic/tfs:ui.look.examine"]);
    assert.equal(merged["lunatic/tfs:ui.affordance.spray"], en["lunatic/tfs:ui.affordance.spray"]);
    const [actionText, reqText] = withLocale({ tag, catalog: merged }, () => [
      renderLabel(packLabel("lunatic/tfs:ui.affordance.wire_frame")),
      tfs("ui.look.requires_quantity", {
        item: renderLabel(packLabel("lunatic/tfs:ui.affordance.spray")),
        quantity: "5",
      }),
    ]);
    assert.equal(actionText, merged["lunatic/tfs:ui.affordance.wire_frame"]);
    assert.equal(
      reqText,
      partial["lunatic/tfs:ui.look.requires_quantity"].replace("{quantity}", "5").replace("{item}", "Spray"),
    );
  }
});

test("literal key-looking player names remain literal and nested catalog args translate", () => {
  const nameKey = "lunatic/tfs:ui.test.name";
  const actionKey = "lunatic/tfs:ui.test.action";
  const locale = {
    tag: "en",
    catalog: { ...globalThis.__lunaticLocale.catalog, [nameKey]: "Translated", [actionKey]: "Give {item}" },
  };
  const [name, action] = withLocale(locale, () => [
    renderLabel(plainLabel(nameKey)),
    renderLabel(packLabel(actionKey, [{ name: "item", value: { ref: { pack: nameKey } } }])),
  ]);
  assert.equal(name, nameKey);
  assert.equal(action, "Give Translated");
});
