// The crew screen a session sits at before it has a body, the waiting card
// when no crew screen is open, and the condition card when its body stops.
import type { Json, UiLabel, UiNode } from "@lunatic/ui";
import { Pane, Stack, camerasFromView } from "@lunatic/ui";
import type { GameplayView } from "./model";
import type { DocumentIdentity, PanelDocument, ScriptState } from "./document-model";
import { scriptAction } from "./document-action";
import { afterlifeCard, afterlifeOf, atBoard } from "./lobby/afterlife";
import { renderLabel } from "./labels";
import { bind, entry, panel, press, row, screen, some, text, type Command } from "./view";
import { preparationIssueLabel, preparationPanels } from "./lobby-character";
import * as S from "./strings";

export interface CrewRoleRow {
  id: string;
  name: string;
  taken: number;
  cap: number | null;
}

export interface CrewScreen {
  doc: DocumentIdentity;
  title: string;
  hint: string;
  fallback: string;
  playing: boolean;
  generatedName: boolean;
  reply: number;
  note: string | null;
  roles: CrewRoleRow[];
}

interface PendingJoin {
  round: number | null;
  docId: number;
  generation: number;
  reply: number;
  role: string;
  retried: boolean;
}

let pendingJoin: PendingJoin | null = null;

function isRecord(value: unknown): value is Record<string, Json> {
  return !!value && typeof value === "object" && !Array.isArray(value);
}

export function isCrewDocument(doc: PanelDocument): boolean {
  const state = doc.state;
  if (state?.document !== "script") return false;
  const channel = (state as { script?: { channel?: unknown } }).script?.channel;
  if (channel === "crew") return true;
  const data = (state as Partial<ScriptState>).data;
  return isRecord(data) && data.kind === "crew";
}

function parseRole(raw: unknown): CrewRoleRow | null {
  if (!isRecord(raw) || typeof raw.id !== "string" || !raw.id) return null;
  const label = isRecord(raw.label) ? renderLabel(raw.label as UiLabel) : (typeof raw.name === "string" ? raw.name : raw.id);
  const taken = typeof raw.taken === "number" && Number.isFinite(raw.taken) && raw.taken >= 0
    ? Math.floor(raw.taken)
    : 0;
  const cap = typeof raw.cap === "number" && Number.isFinite(raw.cap) && raw.cap >= 0
    ? Math.floor(raw.cap)
    : null;
  return { id: raw.id, name: label || raw.id, taken, cap };
}

export function crewScreenOf(
  view: GameplayView,
  panelDocuments?: readonly PanelDocument[],
): CrewScreen | null {
  const doc = (panelDocuments ?? Object.values(view.documents ?? {})).find(isCrewDocument);
  if (!doc) return null;
  const raw = (doc.state as Partial<ScriptState> | undefined)?.data;
  const data = isRecord(raw) ? raw : {};
  const title = isRecord(data.title) ? renderLabel(data.title as UiLabel) : S.tfs("ui.crew.title");
  const hint = isRecord(data.hint) ? renderLabel(data.hint as UiLabel) : S.tfs("ui.crew.hint");
  const fallback = typeof data.fallback === "string" && data.fallback ? data.fallback : "assistant";
  const playing = data.playing !== false;
  const generatedName = data.generated_name === true;
  const reply = typeof data.reply === "number" && Number.isFinite(data.reply) ? data.reply : 0;
  const note = isRecord(data.note) ? (renderLabel(data.note as UiLabel) || null) : null;
  const roles = Array.isArray(data.roles)
    ? data.roles.map(parseRole).filter((item): item is CrewRoleRow => item !== null)
    : [];
  return { doc, title, hint, fallback, playing, generatedName, reply, note, roles };
}

function joinPress(view: GameplayView, crew: CrewScreen, role: string): Command {
  pendingJoin = {
    round: view.state?.round?.round ?? null,
    docId: crew.doc.id,
    generation: crew.doc.generation,
    reply: crew.reply,
    role,
    retried: false,
  };
  return scriptAction(crew.doc, "join", role);
}

/** Re-press once when a live count update advances `crew` generation while our
 *  join press was in flight (`StaleGeneration`, C6). */
export function joinOnView(
  view: GameplayView,
  panelDocuments?: readonly PanelDocument[],
): Command | undefined {
  if (!pendingJoin) return undefined;
  const state = view.state ?? {};
  const round = state.round?.round ?? null;
  if (state.identity?.you != null || round !== pendingJoin.round) {
    pendingJoin = null;
    return undefined;
  }
  const crew = crewScreenOf(view, panelDocuments);
  if (!crew || crew.doc.id !== pendingJoin.docId || crew.reply !== pendingJoin.reply) {
    pendingJoin = null;
    return undefined;
  }
  if (crew.doc.generation <= pendingJoin.generation) return undefined;
  const requested = pendingJoin.role;
  if (pendingJoin.retried || !crew.roles.some((role) => role.id === requested)) {
    pendingJoin = null;
    return undefined;
  }
  pendingJoin.retried = true;
  pendingJoin.generation = crew.doc.generation;
  return scriptAction(crew.doc, "join", requested);
}

function lobbyStage(card: UiNode): UiNode {
  return row("lobby-stage", [
    panel("lobby-lead", [], { cls: ["lobby-stage-lead"] }),
    { ...card, class: [...(card.class ?? []), "lobby-stage-card"] },
    panel("lobby-trail", [], { cls: ["lobby-stage-trail"] }),
  ], { cls: ["lobby-stage"] });
}

export function crewPanels(view: GameplayView, panelDocuments?: readonly PanelDocument[]): UiNode[] {
  const state = view.state ?? {};
  if (state.staff_view) return [];
  if (state.round?.phase === "preparing") return preparationPanels(view, panelDocuments);
  const out: UiNode[] = [];
  const hasOwnedBody = state.identity?.you != null;
  const documents = panelDocuments ?? Object.values(view.documents ?? {});
  const gone = afterlifeOf(view, documents);
  if (gone && !atBoard(gone)) return [afterlifeCard(gone)];
  const crew = !hasOwnedBody ? crewScreenOf(view, documents) : null;
  // Only a body has readings, and the last ones stay until the next greeting:
  // whoever has some without a body lost it and looks on.
  const lostBody = !hasOwnedBody && state.vitals != null;
  const latejoinPrep = state.round?.phase === "playing" && !hasOwnedBody && state.preparation?.can_edit
    ? state.preparation
    : undefined;
  const latejoinPending = state.preparationPending === true;
  const joinPending = latejoinPending && !state.preparationCanQueue;
  const issue = preparationIssueLabel(view);
  if (crew) {
    const playing = (!state.round || state.round.phase === "playing") && crew.playing;
    const showGeneratedNote = crew.generatedName && (!latejoinPrep || !latejoinPrep.draft.name.trim());
    out.push(lobbyStage(
      screen("lobby", {
        toolbar: [Stack("lobby-head", [
          text("lobby-title", crew.title || S.tfs("ui.crew.title"), ["titlebar-title"]),
          text("lobby-hint", crew.hint || S.tfs("ui.crew.hint"), ["hint"]),
        ], { dir: "column", gap: 2, cls: ["grow"] })],
        body: [
          ...(latejoinPrep ? [
            text("preparation/latejoin-hint", S.tfs("ui.lobby.preparation.latejoin_hint"), ["hint"]),
            row("preparation/name-row", [
              text("preparation/name-label", S.tfs("ui.lobby.preparation.name"), ["lobby-field-label"]),
              entry("preparation/name", latejoinPrep.draft.name, (value) => value === latejoinPrep.draft.name ? undefined : ({
                kind: "character_draft",
                round: latejoinPrep.round,
                revision: latejoinPrep.revision,
                draft: { name: value, choices: latejoinPrep.draft.choices ?? {} },
              }), {
                label: S.tfs("ui.lobby.preparation.name"),
                disabled: latejoinPending,
                cls: ["lobby-name-entry"],
              }),
            ], { cls: ["lobby-field"] }),
            ...(latejoinPending ? [text("preparation/pending", S.tfs("ui.lobby.preparation.updating"), ["lobby-pending"])] : []),
          ] : []),
          ...(showGeneratedNote ? [text("crew/generated-name", S.tfs("ui.crew.generated_name"), ["hint"])] : []),
          ...(issue ? [text("preparation/issue", issue, ["lobby-notice"])] : []),
          ...(crew.note ? [text("crew/note", crew.note, ["lobby-notice"])] : []),
          Stack(
            "lobby-jobs",
            crew.roles.length ? crew.roles.map((role) => {
              const id = `job/${role.id}`;
              const full = role.cap !== null && role.taken >= role.cap;
              return row(
                `${id}/box`,
                [
                  text(`${id}/name`, role.name, ["grow"]),
                  text(`${id}/count`, S.crewCount(role.taken, role.cap), ["stock"]),
                  {
                    id,
                    type: "button",
                    text: "",
                    label: role.name,
                    class: ["choice-hit"],
                    event: bind(id, () => joinPress(view, crew, role.id)),
                    ...(!playing || joinPending ? { disabled: true } : {}),
                  },
                ],
                { cls: !playing || full || joinPending ? ["job", "full"] : ["job"] },
              );
            }) : [text("lobby-empty", S.tfs("ui.crew.empty"), ["hint"])],
            { dir: "column", gap: 4 },
          ),
        ],
        ...(state.round ? { footer: [
          row("lobby/round-status", [
            text("lobby/round-status/phase", state.round.phase === "ending"
              ? S.tfs("ui.lobby.phase.ending"
              ) : S.tfs("ui.lobby.phase.playing"), ["lobby-phase"]),
            ...(state.round.paused
              ? [text("lobby/round-status/paused", S.tfs("ui.lobby.paused"), ["lobby-paused"])]
              : []),
          ], { cls: ["lobby-status-footer"] }),
        ] } : {}),
      }, { cls: ["pane", "lobby-board"], fit: true, style: { width: 380, maxHeight: "76%" } }),
    ));
  } else if (
    !hasOwnedBody && !lostBody && !state.remote?.active && !camerasFromView(view).length
    && (state.round?.phase === "playing" || state.round?.phase === "ending")
  ) {
    out.push(lobbyStage(
      Pane(
        "lobby-waiting",
        [
          text("lobby-waiting/title", S.tfs("ui.crew.title"), ["caption"]),
          text("lobby-waiting/label", S.tfs("ui.crew.waiting"), ["hint"]),
        ],
        { cls: ["centered"], style: { width: 320 } },
      ),
    ));
  }
  const body = state.bodyStatus;
  // Whoever looks on from outside a corpse is steerable and may still respawn.
  if (body && (!body.state?.controllable || !body.state?.animate || body.can_respawn))
    out.push(
      Pane(
        "body-state",
        some(
          text("body-title", S.BODY_TITLE, ["caption"]),
          text("body-label", body.state?.label, ["mstate"]),
          body.can_respawn
            ? press("respawn", S.RESPAWN, { kind: "respawn" }, {
                variant: "primary",
              })
            : null,
        ),
        { cls: ["centered"], style: { width: 320 } },
      ),
    );
  return out;
}
