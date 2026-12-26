// What the crew heard, and the one box a crewman answers with. The well
// is a darkened corner of the station rather than a framed panel: a
// screen whose toolbar is the tabs, whose body is the words and whose
// footer is the say line.
import type { UiNode } from "@lunatic/ui";
import { Tabs } from "@lunatic/ui";
import type { GameplayView, LogLine } from "./model";
import { MAIN_HUD_SCOPE, hudCache, act, id as scopeId, type HudScope } from "./hud-scope";
import { bind, entry, press, row, screen, select, some, text, type Command } from "./view";
import * as S from "./strings";

type Tab = "all" | "local" | "radio" | "ooc" | "system" | "players";
type ComposeChannel = "local" | "ooc";
export interface ChatPanelOptions {
  mode?: "all" | "ooc";
  layout?: "hud" | "lobby";
  width?: number | string;
}
interface ChatLocalState {
  tab: Tab;
  historyOpen: boolean;
  composeChannel: ComposeChannel;
}
// Which words are showing, and how far the well is opened. Both are the
// viewer's own choice about a surface, keyed by HUD scope, so they live
// here and never travel: the server is not told which tab is selected.
const chatStates = hudCache<ChatLocalState>();

function chatState(scopeKey: string): ChatLocalState {
  let state = chatStates.get(scopeKey);
  if (!state) {
    state = { tab: "all", historyOpen: false, composeChannel: "local" };
    chatStates.set(scopeKey, state);
  }
  return state;
}

const TABS: [Tab, string][] = [
  ["all", S.CHAT_ALL],
  ["local", S.CHAT_LOCAL],
  ["radio", S.CHAT_RADIO],
  ["ooc", S.tfs("ui.comms.tab_ooc")],
  ["system", S.CHAT_SYSTEM],
];

/** OOC is an explicit line kind; channel and speaker fields classify the
 *  older local, radio and system records only. */
function belongs(line: LogLine | undefined, which: Tab): boolean {
  if (which === "all") return true;
  if (line?.kind === "ooc") return which === "ooc";
  if (line?.channel) return which === "radio";
  if (line?.name) return which === "local";
  return which === "system";
}

function logLine(line: LogLine | undefined, index: number, scope: HudScope): UiNode {
  // Its own name and not its place: a full log drops its oldest line.
  const key = scopeId(scope, `log/${line?.sequence ?? index}`);
  const ooc = line?.kind === "ooc";
  const system = !ooc && !line?.name && !line?.channel;
  return row(
    key,
    some(
      typeof line?.second === "number"
        ? text(`${key}/at`, S.stamp(line.second), ["stamp"])
        : null,
      !ooc && line?.channel ? text(`${key}/chan`, S.channel(line.channel), ["chan"]) : null,
      line?.name
        ? text(`${key}/who`, ooc
          ? S.tfs("ui.comms.ooc_speaker", { name: line.name })
          : S.speaker(line.name), ooc ? ["who", "who-ooc"] : line.channel ? ["who", "who-radio"] : ["who"])
        : null,
      text(`${key}/text`, line?.whisper ? S.tfs("ui.comms.whispered", { text: line.text }) : line?.text ?? "",
        ooc ? ["said", "ooc"] : system ? ["said", "sys"] : ["said"]),
    ),
    { cls: ["line"] },
  );
}

function composer(
  view: GameplayView,
  mode: ChatPanelOptions["mode"],
  scope: HudScope,
  local: ChatLocalState,
): UiNode[] {
  // Preparation may still disclose the generic body grammar while the
  // session has no admitted Mind. Only an identity with `you` can speak
  // locally; every other phase gets the bodyless OOC composer.
  const embodied = view.body && view.state.identity?.you != null;
  const remote = scope.inViewport;
  const ooc = remote ? false : mode === "ooc" || !embodied || local.composeChannel === "ooc";
  const send = (value: string): Command | undefined => {
    if (!value.trim()) return undefined;
    const command: Command = ooc ? { kind: "ooc", text: value } : { kind: "say", text: value };
    return scope.wrap(command);
  };
  return [
    ...(!remote && embodied ? [
      text(scopeId(scope, "chat-channel-label"), S.tfs("ui.comms.channel_label"), ["chat-channel-label"]),
      select(scopeId(scope, "chat-channel"), local.composeChannel, [
        { value: "local", text: S.CHAT_LOCAL },
        { value: "ooc", text: S.tfs("ui.comms.tab_ooc") },
      ], (value) => {
        if (value === "local" || value === "ooc") local.composeChannel = value;
        return undefined;
      }, { label: S.tfs("ui.comms.channel_label"), cls: ["chat-channel"] }),
    ] : []),
    text(scopeId(scope, "composer-label"), ooc ? S.tfs("ui.comms.compose_ooc") : S.CHAT_SAY, ["composer-label"]),
    entry(scopeId(scope, "chat"), "", send, {
      label: ooc ? S.tfs("ui.comms.compose_ooc") : S.CHAT_SAY,
      submitOnly: true,
      clearOnSubmit: true,
      blurOnSubmit: true,
      cls: ["composer-entry"],
    }),
  ];
}

export function chatPanel(
  view: GameplayView,
  options: ChatPanelOptions = {},
  scope: HudScope = MAIN_HUD_SCOPE,
): UiNode[] {
  const local = chatState(scope.scopeKey);
  const players = view.state.players ?? [];
  const hasPlayers = players.length > 0;
  const activeTab = options.mode === "ooc"
    ? "ooc"
    : local.tab === "players" && !hasPlayers
      ? "all"
      : local.tab;
  const baseTabs = options.mode === "ooc" ? TABS.filter(([which]) => which === "ooc") : TABS;
  const tabs: [Tab, string][] = hasPlayers && options.mode !== "ooc"
    ? [...baseTabs, ["players", S.tfs("ui.comms.tab_players")]]
    : baseTabs;
  const historyLimit = local.historyOpen ? 200 : 40;
  let lines: UiNode[];
  if (activeTab === "players") {
    lines = players.map((player, index) => {
      const key = scopeId(scope, `player/${index}`);
      return row(
        key,
        some(
          text(`${key}/label`, player.label, ["who"]),
          player.llm_run ? text(`${key}/llm`, S.tfs("ui.comms.llm_badge"), ["chan"]) : null,
        ),
        { cls: ["line"] },
      );
    });
  } else {
    const log = view.log ?? [];
    const recent: number[] = [];
    for (let index = log.length - 1; index >= 0 && recent.length < historyLimit; index -= 1) {
      if (index in log && belongs(log[index], activeTab)) recent.push(index);
    }
    lines = recent.reverse().map((index) => logLine(log[index], index, scope));
  }
  const lobby = options.layout === "lobby";
  const remote = scope.inViewport;
  return [
    screen(scopeId(scope, "chat-pane"), {
      toolbar: [
        Tabs(scopeId(scope, "chat-tabs"), tabs.map(([which, label]) => ({
          key: which, label, selected: which === activeTab,
          event: bind(scopeId(scope, `chat-tab/${which}`), act(scope, () => { local.tab = which; return undefined; })),
        }))),
        // The way into the whole record: a tab of its own, at the far end.
        press(scopeId(scope, "chat-history"), S.CHAT_HISTORY, act(scope, () => { local.historyOpen = !local.historyOpen; return undefined; }), {
          variant: "ghost",
          cls: local.historyOpen ? ["tab", "tab-on", "at-end"] : ["tab", "at-end"],
        }),
      ],
      body: lines.length ? lines : [text(scopeId(scope, "log-empty"), S.CHAT_EMPTY, ["hint"])],
      footer: composer(view, options.mode, scope, local),
      follow: true,
    }, {
      cls: [
        "pane", "floating-chat",
        ...(lobby ? ["lobby-ooc-screen"] : []),
        ...(remote ? ["remote-chat"] : []),
        ...(local.historyOpen ? ["chat-open"] : []),
      ],
      style: {
        ...(options.width !== undefined ? { width: options.width } : lobby ? {} : { width: "100%" }),
        height: lobby ? "100%" : remote ? (local.historyOpen ? 240 : 160) : (local.historyOpen ? 420 : 250),
        minHeight: lobby ? 0 : remote ? 120 : 205,
        maxHeight: "100%",
      },
      // Each tab is a scroller of its own, so one just opened shows its end.
      ...(options.mode === "ooc" || activeTab === "all" ? {} : { bodyKey: activeTab }),
    }),
  ];
}
