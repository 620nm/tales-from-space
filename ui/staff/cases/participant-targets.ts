import { Field, type UiNode } from "@lunatic/ui";
import { tfs } from "../../strings";
import { entry, select, text } from "../../view";
import { staffLocal } from "../actions";
import { isDecimalId, shortProfileId, type StaffCase, type StaffSession } from "../model";
import { CASE_PAGE_SIZE, caseWindow, restartCasePages } from "./pages";
import { caseAccountIds } from "./records";

export interface Target {
  profile: string;
  session?: string;
  name: string;
  owner: boolean;
}

interface Selection {
  choice: string;
  filter: string;
}

export const choiceKey = (target: Target) => `${target.profile}/${target.session ?? ""}`;

// A trimmed roster has a cursor unless even the first row did not fit.
function partialRoster(session: StaffSession): boolean {
  return !session.profiles.length || ("profiles_next" in session && session.profiles_next != null);
}

/** Only current cards supply session IDs. Case evidence still permits profile decisions. */
export function targets(session: StaffSession, page: StaffCase | null): Target[] {
  const historical = new Set(page ? caseAccountIds(page) : []);
  for (const row of page?.participantActions ?? []) historical.add(row.profile);
  const rows: Target[] = [];
  const ownTargets: Target[] = [];
  const operator = session.operator;
  for (const card of session.profiles) {
    if (!isDecimalId(card.session)) continue;
    historical.delete(card.id);
    const own = card.id === operator?.id;
    const owner = card.role === "owner" || own && operator?.role === "owner";
    (own ? ownTargets : rows).push({ profile: card.id, session: card.session, name: card.username, owner });
  }
  const name = partialRoster(session) ? tfs("ui.staff.participant.unlisted") : tfs("ui.staff.participant.offline");
  for (const profile of historical) {
    const own = profile === operator?.id;
    (own ? ownTargets : rows).push({ profile, name, owner: own && operator?.role === "owner" });
  }
  return ownTargets.length ? rows.concat(ownTargets) : rows;
}

/** Search the loaded roster and case before paging. Keep the reviewed identity independent of row position. */
export function targetPicker(
  id: string, session: StaffSession, item: StaffCase | null, page: StaffCase | null,
  { choice, filter }: Selection, update: (next: Selection) => void,
) {
  const rows = targets(session, page);
  const chosen = choice ? rows.find((row) => choice.startsWith(row.profile) && choiceKey(row) === choice) : undefined;
  const selected = chosen ? choice : "";
  const state = staffLocal(session);
  const query = filter.trim().toLowerCase();
  const matches = query ? rows.filter((row) => row.profile.includes(query)
    || row.session && (row.session.includes(query) || row.name.toLowerCase().includes(query))) : rows;
  const targetPage = caseWindow(state, item, "targets", matches);
  const label = tfs("ui.staff.participant.choose");
  const navigation = targetPage.navigation(`${id}/page`, label);
  const nodes: UiNode[] = [];
  const partial = partialRoster(session);
  if (partial && (rows.length || "profiles_next" in session)) {
    nodes.push(text(`${id}/partial`, tfs("ui.staff.participant.partial"), ["staff-muted"]));
  }
  if (rows.length > CASE_PAGE_SIZE || filter) {
    const caption = tfs("ui.staff.participant.filter");
    nodes.push(Field(`${id}/filter/field`, caption, entry(`${id}/filter`, filter, (value) => {
      if (value !== filter) {
        restartCasePages(state, "targets");
        update({ choice: selected, filter: value });
      }
      return undefined;
    }, { label: caption })));
  }
  if (navigation) nodes.push(navigation);
  if (!matches.length) nodes.push(text(`${id}/empty`, tfs("ui.staff.participant.empty"), ["staff-muted"]));
  const visible = chosen && !targetPage.items.includes(chosen) ? [chosen, ...targetPage.items] : targetPage.items;
  const choices = visible.map((target) => {
    const profile = shortProfileId(target.profile);
    const text = target.session
      ? tfs("ui.staff.participant.live_choice", { name: target.name, profile, session: target.session })
      : partial ? tfs("ui.staff.participant.unlisted_choice", { profile }) : tfs("ui.staff.participant.offline_choice", { profile });
    return { value: choiceKey(target), text };
  });
  nodes.push(select(id, selected, [{ value: "", text: label }, ...choices], (value) => {
    if (value !== selected && (!value || choices.some((choice) => choice.value === value))) update({ choice: value, filter });
    return undefined;
  }, { label, disabled: !choices.length }));
  return { chosen, nodes };
}
