import { staffSettings, type SettingsLabel } from "@lunatic/pack-ui/staff-settings";
import type { Json } from "@lunatic/ui";
import { tfs } from "../strings";
import type { StaffSession } from "./model";
import * as S from "./strings";

export const settingsTitle = tfs("ui.staff.settings.title");

/** The SDK owns the controls and the server supplies declaration descriptions. */
export const settingsLabel: SettingsLabel = (name) => {
  switch (name) {
    case "cancel": return S.CANCEL;
    case "confirm": return S.CONFIRM;
    case "current": return S.CURRENT;
    case "locked": return S.READ_ONLY;
    default: return tfs(`ui.staff.settings.${name}`);
  }
};

export const settings = staffSettings(settingsLabel);

// Keep the draft on a trip to another tab. A new operator or round has to
// open the tool explicitly, even if the new view also grants control.
let tab: { operator: string; round: string; visible: boolean } | undefined;

export function settingsAvailable(raw: Json, session: StaffSession | null): boolean {
  const available = !!session?.operator && settings.available(raw);
  if (!available || (tab && (tab.operator !== session?.operator?.id || tab.round !== session.roundId))) {
    tab = undefined;
    settings.clear();
  }
  return available;
}

export function settingsOpen(): boolean {
  return tab?.visible === true;
}

export function showSettings(raw: Json, session: StaffSession) {
  if (!settingsAvailable(raw, session) || !session.operator || settings.busy) return;
  if (tab) {
    tab.visible = true;
    return;
  }
  tab = { operator: session.operator.id, round: session.roundId, visible: true };
  return settings.refresh(raw)?.action;
}

export function hideSettings(): void {
  if (tab) tab.visible = false;
}
