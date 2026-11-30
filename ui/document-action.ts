import type { Json } from "@lunatic/ui";
import type { DocumentIdentity } from "./document-model";
import type { Command } from "./view";

/** `attach` names a top-level string key of `payload` that crosses beside
 *  the JSON rather than inside it, so a body-sized text never pays escaping
 *  against the act's wire bound. */
export function documentAction(
  doc: DocumentIdentity,
  act: string,
  payload: Json,
  attach?: string,
): Command {
  return {
    kind: "document",
    document: doc.id,
    generation: doc.generation,
    act,
    payload,
    ...(attach === undefined ? {} : { attach }),
  };
}

/** Script documents accept one bounded string value, including button acts. */
export const scriptAction = (
  doc: DocumentIdentity,
  act: string,
  value = "",
): Command => documentAction(doc, act, { value }, "value");
