import type { GuestUi, Json, UiNode } from "@lunatic/ui";
import { Button, Stack, clientReport } from "@lunatic/ui";
import type { GameplayView } from "../model";
import { begin, bind, event, screen, text } from "../view";
import { casesWorkspace } from "./cases";
import { economyViewAction, economyWorkspace } from "./economy";
import { liveOverlay, liveWorkspace } from "./live";
import { localPress, request, profileCard, resetStaffLocal, staffLocal } from "./actions";
import { readStaff, type StaffSession } from "./model";
import * as S from "./strings";
import { staffNotice } from "./notice";
import { applyFlowLocal, caseFlowPending, keepStaffSelection, staffViewAction, stopStaffWait } from "./flows";
import { cursorReopenQuery, resetRecordCaches } from "./cases/records";
import { participantBusy, participantViewAction } from "./cases/participant";
import { staffRequest } from "./shared/actions";
import { observeStaffResponse, staffDispatch, staffReadBusy, waitingForStaffReply } from "./shared/requests";
import { beginProfileRender, profileViewAction } from "./profile/flows";
import { observeFreezeReply } from "./live/state";
import { observeRoundReply, roundOperatorBar } from "./round";
import { hideSettings, settings, settingsAvailable, settingsOpen, settingsTitle, showSettings } from "./settings";

/** Staff package entry; the ordinary gameplay package never renders this. */
export function staffScreen(view: GameplayView): UiNode | null {
  const session = readStaff(view);
  const raw = view as unknown as Json;
  const canConfigure = settingsAvailable(raw, session);
  observeFreezeReply(session);
  if (!session || !session.allowed) return null;
  beginProfileRender(session);
  const state = staffLocal(session);
  applyFlowLocal(session, state);
  const panel = settingsOpen() ? settings.render(raw) : null;
  const workspace = panel ? "settings" : !session.active && state.workspace === "live" ? "cases" : state.workspace;
  if (session.active) bind("staff/exit", () => request(session, { kind: "exit" }));
  const body = panel ?? (workspace === "cases"
    ? casesWorkspace(session)
    : workspace === "economy"
    ? economyWorkspace(session)
    : liveWorkspace(session));
  const notice = staffNotice(session);
  const roundBar = panel ? null : roundOperatorBar(session, view.state.round, clientReport(raw));
  const overlay = session.active && workspace === "live" ? liveOverlay(session) : null;
  const waiting = panel || participantBusy() ? null : waitingForStaffReply();
  const headerChildren: UiNode[] = [
    text("staff/header/brand", brandText(S.TITLE), ["staff-brand"]),
    Stack("staff/header/perspective", [
      text("staff/header/perspective/label", S.PERSPECTIVE.toUpperCase(), ["staff-header-perspective-label"]),
      text("staff/header/perspective/value", `${S.PERSPECTIVE} · ${S.SERVER_GRANTED}`, ["staff-header-perspective-value"]),
    ], { cls: ["staff-header-perspective"], gap: 2, align: "start", dir: "column" }),
    session.operator
      ? headerProfile(session)
      : text("staff/header/no-operator", S.NO_ACCESS, ["staff-muted"]),
  ];
  if (!panel) headerChildren.push(localPress("staff/header/inspector",
    state.inspectorOpen ? S.CLOSE_INSPECTOR : S.TOGGLE_INSPECTOR,
    () => { state.inspectorOpen = !state.inspectorOpen; }, { variant: "ghost" }));
  if (session.active) {
    headerChildren.push(
      { id: "staff/header/exit", type: "button", class: ["btn", "btn-ghost"], text: S.EXIT, event: "staff/exit" },
    );
  }
  const root = screen("staff/shell", {
    toolbar: [
      Stack("staff/header", headerChildren, { cls: ["staff-header"], gap: 16, align: "center" }),
      Stack("staff/navigation", [
        text("staff/navigation/status", session.active ? S.RUNNING : S.ENTER, [session.active ? "staff-good" : "staff-warning"]),
        text("staff/navigation/round", `${session.roundId} · ${S.REVISION(session.revision)}`, ["staff-mono", "staff-muted"]),
        session.hold ? text("staff/navigation/hold", S.HOLD, ["staff-warning"]) : null,
        waiting ? localPress(`staff/navigation/stop-wait/${waiting}`, S.STOP_WAITING,
          () => stopStaffWait(session, waiting), { variant: "ghost", tooltip: S.STOP_WAITING_HINT }) : null,
      ].filter(Boolean) as UiNode[], { cls: ["staff-status-bar"], gap: 8, align: "center" }),
      roundBar,
      { id: "staff/body/workspaces", type: "panel", class: ["staff-workspace-tabs"], children: [workspaceTabs(session, workspace, canConfigure)] },
    ].filter(Boolean) as UiNode[],
    body: [
      body,
    ],
    footer: [
      text("staff/footer/audience", notice?.message ?? S.SERVER_GRANTED, [notice?.tone ?? "staff-muted"]),
      text("staff/footer/target", panel ? settingsTitle : session.inspector ? S.SELECTED(session.inspector.target.id) : S.SELECT_TARGET, ["staff-mono"]),
      text("staff/footer/round", `${session.roundId} · ${S.REVISION(session.revision)}`, ["staff-mono", "staff-muted"]),
    ],
    overlay: overlay ? [overlay] : [],
  }, { cls: panel ? ["staff-shell", "staff-settings-shell"]
    : session.active ? ["staff-shell"] : ["staff-shell", "staff-shell-desk"] });
  return root;
}

type Workspace = ReturnType<typeof staffLocal>["workspace"];

function workspaceTabs(session: StaffSession, workspace: Workspace | "settings", canConfigure: boolean): UiNode {
  const state = staffLocal(session);
  const busy = settings.busy || participantBusy();
  const labels = { live: S.LIVE, cases: S.CASES, economy: S.ECONOMY, settings: settingsTitle };
  function tab(name: Workspace | "settings"): UiNode {
    const blocked = busy || (name === "settings" && (caseFlowPending(session) || staffReadBusy()));
    return Button(`staff/workspace-nav/${name}`, labels[name], {
      variant: "ghost", disabled: blocked,
      cls: ["staff-workspace-tab", ...(workspace === name ? ["staff-workspace-tab-selected"] : [])],
      event: bind(`staff/workspace/${name}`, (e, raw) => {
        if (blocked || e.type !== "activate") return;
        if (name === "settings") {
          if (!raw || staffReadBusy() || caseFlowPending(session)) return;
          const current = readStaff(raw as unknown as GameplayView);
          if (current && current.operator?.id === session.operator?.id && current.roundId === session.roundId)
            return showSettings(raw, current);
          return;
        }
        hideSettings();
        keepStaffSelection(session);
        state.workspace = name;
        return undefined;
      }),
    });
  }
  const tabs = session.active ? [tab("live")] : [];
  tabs.push(tab("cases"), tab("economy"));
  if (canConfigure) tabs.push(tab("settings"));
  return {
    id: "staff/workspace-nav", type: "row", class: ["staff-workspace-nav"], children: tabs,
  };
}

function brandText(title: string): string {
  return title.replace(/\s*\/\s*/, "\n/ ");
}

function headerProfile(session: StaffSession): UiNode {
  const card = profileCard("staff/header/operator", session.operator, "", settingsOpen() ? undefined : session);
  return { ...card, class: [...(card.class ?? []), "staff-header-profile"] };
}

/** A refused page cursor reopens its query once no response chain is in flight. */
function cursorReopenAction(session: StaffSession | null) {
  if (!session || !session.allowed || caseFlowPending(session)) return undefined;
  const reopen = cursorReopenQuery(session);
  return reopen ? staffRequest(session, reopen) : undefined;
}

const ui: GuestUi = {
  onView(raw) {
    const view = raw as unknown as GameplayView;
    const session = readStaff(view);
    const client = clientReport(raw);
    settings.onView(raw);
    settingsAvailable(raw, session);
    const observed = observeStaffResponse(session, client);
    if (observed.retireSession) {
      resetStaffLocal();
      resetRecordCaches();
    }
    observeFreezeReply(session);
    observeRoundReply(session, view.state.round, client);
    // Remember case pages even when a participant receipt owns the next read.
    const participantAction = participantViewAction(session, client);
    const caseAction = staffViewAction(session, observed);
    if (participantAction) return staffDispatch(participantAction);
    if (participantBusy() || settingsOpen()) return {};
    const economyAction = economyViewAction(session);
    const profileAction = profileViewAction(session);
    return staffDispatch(caseAction ?? economyAction ?? profileAction ?? cursorReopenAction(session));
  },
  render(raw) {
    begin();
    return staffScreen(raw as unknown as GameplayView) ?? { id: "staff/empty", type: "panel" };
  },
  onEvent(e, raw) {
    if (e.id.startsWith("settings/"))
      return settingsOpen() ? settings.onEvent(e, raw) : undefined;
    if (e.id !== "staff/exit" && (settings.busy
        || (participantBusy() && !e.id.startsWith("staff/cases/participant/")))) return {};
    return staffDispatch(event(e, raw).action);
  },
};

export default ui;
