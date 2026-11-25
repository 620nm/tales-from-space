import assert from "node:assert/strict";
import { loadEnglishLocale } from "./locale.mjs";

const outcomes = [];
Object.defineProperty(globalThis, "__lunaticRecordLabelOutcomes", {
  value: (...reasons) => { outcomes.push(...reasons); },
});
const { locale: _, ...guestView } = await loadEnglishLocale();
globalThis.__lunaticLocale = guestView;

/** Check and consume the outcomes a direct SDK test expects. */
export function assertLabelOutcomes(expected) {
  assert.deepEqual(outcomes, expected, "unexpected direct SDK label outcomes");
  outcomes.length = 0;
}
process.once("exit", () => assertLabelOutcomes([]));
