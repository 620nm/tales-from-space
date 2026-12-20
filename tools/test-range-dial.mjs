import assert from "node:assert/strict";
import { resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { test } from "node:test";

const engine = process.argv[2] ?? process.env.LUNATIC_ENGINE;
if (!engine) throw Error("Pass the engine checkout path.");
const { build } = await import(
  pathToFileURL(resolve(engine, "pack-ui/node_modules/esbuild/lib/main.js"))
);
const result = await build({
  stdin: {
    contents: [
      "export { begin, event } from './view';",
      "export { MAX_DIAL_ACTION_BYTES, formatDialValue, rangeDial } from './documents/range-dial';",
      "export { dockBody } from './documents/dock';",
      "export { linkedPipeBody, pipePanelBody } from './documents/pipe-panel';",
      "export { vesselBody } from './documents/vessel';",
    ].join("\n"),
    resolveDir: fileURLToPath(new URL("../ui", import.meta.url)),
    loader: "ts",
  },
  alias: { "@lunatic/ui": resolve(engine, "pack-ui/sdk/index.ts") },
  bundle: true,
  format: "esm",
  platform: "node",
  write: false,
});
const UI = await import(
  `data:text/javascript;base64,${Buffer.from(result.outputFiles[0].text).toString("base64")}`
);

const DOC = { id: 12, generation: 1, title: "machine" };

function expectActionValue(eventId, expectedAct, kind = "press", value) {
  const { action } = UI.event(
    value === undefined ? { id: eventId, kind } : { id: eventId, kind, value },
  );
  assert.ok(action, `expected action for ${eventId}`);
  assert.equal(action.kind, "document");
  assert.equal(action.act, expectedAct);
  const raw = action.payload?.value;
  assert.equal(typeof raw, "string", `action payload value for ${eventId}`);
  assert.ok(
    Buffer.byteLength(raw, "utf8") <= UI.MAX_DIAL_ACTION_BYTES,
    `${expectedAct} payload ${JSON.stringify(raw)} exceeds ${UI.MAX_DIAL_ACTION_BYTES} bytes`,
  );
  return raw;
}

test("formatDialValue strips IEEE-754 drift and always stays within 16 bytes", () => {
  const exactCases = [
    [0.7000000000000001, "0.7"],
    [0.8250000000000001, "0.825"],
    [0.6749999999999999, "0.675"],
    [0.6000000000000001, "0.6"],
    [0.8400000000000001, "0.84"],
    [0.15000000000000002, "0.15"],
    [101.325, "101.325"],
    [273.15, "273.15"],
    [1000, "1000"],
    [0, "0"],
    [-0, "0"],
    [Number.NaN, "0"],
    [Number.POSITIVE_INFINITY, "0"],
  ];
  for (const [input, expected] of exactCases) {
    const out = UI.formatDialValue(input);
    assert.equal(out, expected, `formatDialValue(${input})`);
    assert.ok(Buffer.byteLength(out, "utf8") <= 16);
  }
  const largeCases = [
    1000000000.123456,
    -9999999999999999,
    1e25,
    -1.23456789012345e100,
    1000000000000,
  ];
  for (const input of largeCases) {
    const out = UI.formatDialValue(input);
    assert.ok(
      Buffer.byteLength(out, "utf8") <= 16,
      `formatDialValue(${input}) -> ${JSON.stringify(out)} exceeds 16 bytes`,
    );
    assert.ok(Number.isFinite(Number(out)), `${out} parses as a finite number`);
  }
  assert.equal(UI.formatDialValue(1000000000000), "1e+12");
});

test("chem_dispenser dock dial steps past 0.800 and 0.700 without stalling", () => {
  const stepDock = (startValue, buttonSuffix, count) => {
    let current = startValue;
    const seen = [];
    for (let i = 0; i < count; i += 1) {
      UI.begin();
      UI.dockBody(
        "doc/12/1",
        DOC,
        {
          kind: "dock",
          mode: "mint",
          amount: { value: current, min: 0.025, max: 10, step: 0.025, decimals: 3 },
          shelf: [],
        },
        { "dock.powered": { kind: "reading", value: true } },
        true,
      );
      const sent = expectActionValue(`doc/12/1/set/amount/${buttonSuffix}`, "amount");
      seen.push(sent);
      current = Number(sent);
    }
    return seen;
  };

  assert.deepEqual(stepDock(0.75, "raise", 10), [
    "0.775",
    "0.8",
    "0.825",
    "0.85",
    "0.875",
    "0.9",
    "0.925",
    "0.95",
    "0.975",
    "1",
  ]);
  assert.deepEqual(stepDock(0.75, "lower", 10), [
    "0.725",
    "0.7",
    "0.675",
    "0.65",
    "0.625",
    "0.6",
    "0.575",
    "0.55",
    "0.525",
    "0.5",
  ]);
});

test("mixer, mixer/airmix, and temperature_pump ratio dials step full range within 16 bytes", () => {
  const stepRatio = (machine, startRatio, buttonSuffix, count) => {
    let current = startRatio;
    const seen = [];
    for (let i = 0; i < count; i += 1) {
      UI.begin();
      UI.pipePanelBody(
        "doc/12/1",
        DOC,
        { kind: "pipe", machine },
        {
          on: { kind: "bool", value: true },
          ratio: { kind: "number", value: current, min: 0, max: 1, step: 0.05, decimals: 2 },
          ...(machine === "mixer"
            ? {
                in_kpa: { kind: "reading", value: 100 },
                side_kpa: { kind: "reading", value: 100 },
                out_kpa: { kind: "reading", value: 100 },
              }
            : {
                in_k: { kind: "reading", value: 293.15 },
                out_k: { kind: "reading", value: 293.15 },
              }),
        },
        true,
      );
      const sent = expectActionValue(`doc/12/1/set/ratio/${buttonSuffix}`, "ratio");
      seen.push(sent);
      current = Number(sent);
    }
    return seen;
  };

  assert.deepEqual(stepRatio("mixer", 0.5, "raise", 10), [
    "0.55",
    "0.6",
    "0.65",
    "0.7",
    "0.75",
    "0.8",
    "0.85",
    "0.9",
    "0.95",
    "1",
  ]);
  assert.deepEqual(stepRatio("mixer", 0.79, "raise", 5), [
    "0.84",
    "0.89",
    "0.94",
    "0.99",
    "1",
  ]);
  assert.deepEqual(stepRatio("temperature_pump", 0.0, "raise", 20), [
    "0.05",
    "0.1",
    "0.15",
    "0.2",
    "0.25",
    "0.3",
    "0.35",
    "0.4",
    "0.45",
    "0.5",
    "0.55",
    "0.6",
    "0.65",
    "0.7",
    "0.75",
    "0.8",
    "0.85",
    "0.9",
    "0.95",
    "1",
  ]);

  // Manual percentage entry with displayScale=100 cleans division drift (`29.1 / 100`).
  UI.begin();
  UI.pipePanelBody(
    "doc/12/1",
    DOC,
    { kind: "pipe", machine: "mixer" },
    {
      ratio: { kind: "number", value: 0.5, min: 0, max: 1, step: 0.05, decimals: 2 },
      side_kpa: { kind: "reading", value: 100 },
    },
    true,
  );
  assert.equal(expectActionValue("doc/12/1/set/ratio/value", "ratio", "submit", "29.1"), "0.291");

  // Linked remote pipe control also emits drift-free ratios.
  UI.begin();
  UI.linkedPipeBody(
    "doc/12/1/linked/0",
    DOC,
    {
      address: "02-4a",
      name: "mixer",
      live: {
        ratio: { kind: "number", value: 0.55, min: 0, max: 1, step: 0.05, decimals: 2 },
        side_kpa: { kind: "reading", value: 100 },
      },
    },
    true,
  );
  const { action } = UI.event({ id: "doc/12/1/linked/0/set/ratio/raise", kind: "press" });
  assert.equal(action?.act, "remote_set");
  assert.equal(action?.payload?.value, "02-4a/ratio/0.6");
});

test("vesselBody and one-sided rangeDial format steps cleanly within 16 bytes", () => {
  let current = 0.0;
  const seen = [];
  for (let i = 0; i < 6; i += 1) {
    UI.begin();
    UI.vesselBody(
      "doc/12/1",
      DOC,
      { kind: "canister", liquid: true },
      {
        valve_open: { kind: "bool", value: false },
        rate_lps: { kind: "number", value: current, min: 0, max: 20, step: 0.1, decimals: 1 },
      },
      true,
    );
    const sent = expectActionValue("doc/12/1/set/rate_lps/raise", "rate_lps");
    seen.push(sent);
    current = Number(sent);
  }
  assert.deepEqual(seen, ["0.1", "0.2", "0.3", "0.4", "0.5", "0.6"]);

  // One-sided fallback (no max) also strips IEEE-754 step drift.
  let openCurrent = 0.55;
  const committed = [];
  for (let i = 0; i < 3; i += 1) {
    UI.begin();
    UI.rangeDial("doc/12/1/open", {
      label: "Ratio",
      value: openCurrent,
      min: 0,
      step: 0.05,
      decimals: 2,
      onCommit: (next) => {
        committed.push(next);
        return {
          kind: "document",
          document: DOC.id,
          generation: DOC.generation,
          act: "open",
          payload: { value: UI.formatDialValue(next) },
        };
      },
    });
    const sent = expectActionValue("doc/12/1/open/raise", "open");
    openCurrent = Number(sent);
  }
  assert.deepEqual(committed, [0.6, 0.65, 0.7]);
});
