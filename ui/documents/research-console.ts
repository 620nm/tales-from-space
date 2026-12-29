// Station Research Console (`content/lib/research/console.luau`):
// link status header, core identity readout, department palette accents,
// and an `UnlockTree` wired through `ui/view.ts` `bind()` without nested scroll.
import type {
  Json, StyleValue, Tone, UiEvent, UiLabel, UiNode,
  UnlockFeed, UnlockFeedNode, UnlockFeedText, UnlockTreeState,
} from "@lunatic/ui";
import {
  IconButton, Notice, Scroll, Section, Stack, UnlockTree, color, dispatchUnlockTreeEvent,
  sortNodesReadingOrder, unlockFeedFromDocument,
} from "@lunatic/ui";
import { scriptAction } from "../document-action";
import type {
  DocumentIdentity, PanelDocument, ResearchConsoleState, ResearchQueueEntry,
} from "../document-model";
import { isStaleRemoteKey } from "../hud-scope";
import { readoutText } from "../labels";
import * as S from "../strings";
import {
  bind, column, entry, press, row, select, some, text,
  type Choice, type Command, type Handler,
} from "../view";

/** Toolbar and non-scrolling height-chained body rendered inside `doc-pane`. */
export interface ResearchConsoleParts {
  toolbar: UiNode[];
  body: UiNode[];
}

/** Optional layout slots reserved for follow-on features (P131.12 queue panel,
 *  P131.16 AI inspector perspective switch); omitted until wired. */
export interface ResearchConsoleExtensions {
  toolbarExtra?: readonly UiNode[];
  bodyExtra?: readonly UiNode[];
  detailWidth?: number;
}

const TFS_PREFIX = "lunatic/tfs:";
const MAX_REFUSE_REASON_BYTES = 128;
const PALETTE_DEPT_ORDER = ["general", "engineering", "medical", "security", "supply", "science"] as const;
const PALETTE_DEPT_KEYS: Readonly<Record<string, string>> = {
  general: "research.dept.general",
  engineering: "research.dept.engineering",
  medical: "research.dept.medical",
  security: "research.dept.security",
  supply: "research.dept.supply",
  science: "research.dept.science",
  ai: "research.dept.ai",
  cargo: "research.dept.cargo",
  generic: "research.dept.generic",
  service: "research.dept.service",
};

const treeStateByDoc = new Map<string, UnlockTreeState>();
const selectedDeptByDoc = new Map<string, string>();
const docKey = (prefix: string, doc: DocumentIdentity): string => `${prefix}/${doc.id}/${doc.generation}`;

const capped = (value: string, max: number): string =>
  [...value].slice(0, Math.max(0, max)).join("");

/** Retain transient `UnlockTreeState` and queue picker state only for open documents. */
export function retainResearchConsoleState(open: readonly PanelDocument[], prefix = "doc"): void {
  const keep = new Set<string>();
  for (const doc of open) {
    const base = docKey(prefix, doc);
    keep.add(base);
    keep.add(`${base}/ai`);
  }
  const scopePrefix = `${prefix}/`;
  for (const key of treeStateByDoc.keys()) {
    if (key.startsWith(scopePrefix) && !keep.has(key)) treeStateByDoc.delete(key);
  }
  for (const key of selectedDeptByDoc.keys()) {
    if (key.startsWith(scopePrefix) && !keep.has(key)) selectedDeptByDoc.delete(key);
  }
}

/** Drop remote research console state outside `activePrefix` (or all when null). */
export function sweepRemoteResearchConsoleState(activePrefix: string | null): void {
  const keepPrefix = activePrefix ? `${activePrefix}/` : null;
  for (const key of treeStateByDoc.keys()) {
    if (
      isStaleRemoteKey(key, activePrefix) ||
      (key.startsWith("remote/") && (!keepPrefix || !key.startsWith(keepPrefix)))
    ) {
      treeStateByDoc.delete(key);
    }
  }
  for (const key of selectedDeptByDoc.keys()) {
    if (
      isStaleRemoteKey(key, activePrefix) ||
      (key.startsWith("remote/") && (!keepPrefix || !key.startsWith(keepPrefix)))
    ) {
      selectedDeptByDoc.delete(key);
    }
  }
}

function resolveCatalogKey(key: string): string {
  if (!key) return "";
  if (key.startsWith(TFS_PREFIX)) return S.tfs(key.slice(TFS_PREFIX.length));
  if (key.includes(":") || key.startsWith("engine.")) return S.word(key);
  return S.tfs(key);
}

/** Resolve an `UnlockFeedText` entry using pack-scoped keys when unprefixed. */
export function resolveResearchFeedText(value: UnlockFeedText | null | undefined): string {
  if (!value || typeof value !== "object") return "";
  if ("t" in value && typeof value.t === "string") return value.t;
  if ("k" in value && typeof value.k === "string") return resolveCatalogKey(value.k);
  return "";
}

const labelOrEmpty = (value: UiLabel | null | undefined): string =>
  value == null ? "" : readoutText(value as unknown as Json);

const PALETTE_DEPT_ALIASES: Readonly<Record<string, string>> = {
  general: "generic",
  generic: "general",
  supply: "cargo",
  cargo: "supply",
};

function paletteHex(palette: Record<string, string> | undefined, key: string): string | undefined {
  if (!palette || !key) return undefined;
  if (Object.prototype.hasOwnProperty.call(palette, key)) {
    const raw = palette[key];
    if (typeof raw === "string") return color(raw);
  }
  const alias = PALETTE_DEPT_ALIASES[key];
  if (alias && Object.prototype.hasOwnProperty.call(palette, alias)) {
    const raw = palette[alias];
    if (typeof raw === "string") return color(raw);
  }
  return undefined;
}

/** Map a feed currency id (e.g. `lunatic/tfs:research.pts.science`) to its hex accent. */
export function paletteHexForCurrency(
  currencyId: string,
  palette: Record<string, string> | undefined,
): string | undefined {
  if (!palette || !currencyId) return undefined;
  const direct = paletteHex(palette, currencyId);
  if (direct) return direct;
  const dot = currencyId.lastIndexOf(".");
  return dot >= 0 && dot + 1 < currencyId.length
    ? paletteHex(palette, currencyId.slice(dot + 1))
    : undefined;
}

const accentBorder = (hex: string, width: number): Record<string, StyleValue> => ({
  width,
  style: "solid",
  color: hex,
});

function resolveSelectedNode(feed: UnlockFeed, selected: number | undefined): UnlockFeedNode | undefined {
  if (selected !== undefined && Number.isInteger(selected) && selected >= 0 && selected < feed.nodes.length) {
    return feed.nodes[selected];
  }
  const first = feed.nodes.length > 0 ? sortNodesReadingOrder(feed.nodes)[0] : undefined;
  return first !== undefined ? feed.nodes[first] : undefined;
}

function unlockCaptionFor(node: UnlockFeedNode | undefined, unlockLabel: string): string | undefined {
  if (!node || node.v === "outline") return undefined;
  if (node.s === "unlocked") return S.tfs("research.console.unlocked");
  if (node.s === "excluded") return S.tfs("research.console.excluded");
  if (node.s === "locked") return S.tfs("research.console.locked");
  return unlockLabel;
}

interface WireTreeOptions {
  treeId: string;
  canUnlock: boolean;
  unlockCaption: string | undefined;
  currencyAccents: ReadonlyMap<string, string>;
  costAccents: ReadonlyMap<string, string>;
}

function wireUnlockTree(node: UiNode, handleEvent: Handler, opts: WireTreeOptions): UiNode {
  let next: UiNode = node;
  if (node.id === `${opts.treeId}/unlock`) {
    const nextClass = !opts.canUnlock && node.class
      ? Array.from(new Set(node.class.map((cls) => (cls === "btn-primary" ? "btn-default" : cls))))
      : node.class;
    next = {
      ...next,
      ...(nextClass ? { class: nextClass } : {}),
      ...(opts.unlockCaption ? { text: opts.unlockCaption } : {}),
      ...(!opts.canUnlock ? { disabled: true } : {}),
    };
  }
  const currencyHex = opts.currencyAccents.get(node.id);
  const costHex = currencyHex ? undefined : opts.costAccents.get(node.id);
  if (currencyHex) {
    // theme-lint: allow
    next = { ...next, style: { ...next.style, borderLeft: accentBorder(currencyHex, 4) } };
  } else if (costHex) {
    // theme-lint: allow
    next = { ...next, style: { ...next.style, borderLeft: accentBorder(costHex, 3), paddingLeft: 6 } };
  }
  if (typeof next.event === "string" && next.event.length > 0) {
    next = { ...next, event: bind(next.event, handleEvent) };
  }
  if (next.children?.length) {
    next = { ...next, children: next.children.map((child) => wireUnlockTree(child, handleEvent, opts)) };
  }
  return next;
}

/** Options for building a bound `UnlockTree` shared by research and station AI consoles. */
export interface WiredUnlockTreeOptions {
  treeId: string;
  feed: UnlockFeed;
  state: UnlockTreeState;
  getState?: () => UnlockTreeState;
  canUnlock: boolean;
  unlockLabel: string;
  emptyPrompt: string;
  detailWidth?: number;
  palette?: Record<string, string>;
  onStatePatch: (patch: Partial<UnlockTreeState>) => void;
  onUnlock: (nodeId: string) => Command | undefined;
}

/** Render and bind a shared `UnlockTree` with optional palette accents and unlock gating. */
export function buildWiredUnlockTree(opts: WiredUnlockTreeOptions): UiNode {
  const { treeId, feed, state: localState, canUnlock } = opts;
  const handleTreeEvent: Handler = (e: UiEvent): Command | undefined =>
    dispatchUnlockTreeEvent<Command>(treeId, e, feed, opts.getState?.() ?? localState, {
      onSelect: (displayIndex) => {
        opts.onStatePatch({ selected: displayIndex });
        return undefined;
      },
      onMode: (mode) => {
        opts.onStatePatch({ mode });
        return undefined;
      },
      onZoom: (zoom) => {
        opts.onStatePatch({ zoom });
        return undefined;
      },
      onUnlock: (nodeId) => (canUnlock ? opts.onUnlock(nodeId) : undefined),
    });

  const currencies = Array.isArray(feed.cur) ? feed.cur : [];
  const currencyAccents = new Map<string, string>();
  if (opts.palette) {
    currencies.forEach((cur, index) => {
      const hex = paletteHexForCurrency(cur.id, opts.palette);
      if (hex) currencyAccents.set(`${treeId}/cur/${index}`, hex);
    });
  }
  const selectedNode = resolveSelectedNode(feed, localState.selected);
  const costAccents = new Map<string, string>();
  if (
    opts.palette
    && selectedNode?.v === "full"
    && Array.isArray(selectedNode.c)
    && selectedNode.c.length > 0
    && currencies.length > 0
  ) {
    selectedNode.c.forEach((clause, index) => {
      const primary = clause.c[0] !== undefined ? currencies[clause.c[0]] : undefined;
      const hex = primary ? paletteHexForCurrency(primary.id, opts.palette) : undefined;
      if (hex) costAccents.set(`${treeId}/detail/costs/list/${index}`, hex);
    });
  }

  const rawTree = UnlockTree(treeId, {
    feed,
    state: localState,
    event: treeId,
    resolveText: resolveResearchFeedText,
    emptyPrompt: opts.emptyPrompt,
    ...(opts.detailWidth !== undefined ? { detailWidth: opts.detailWidth } : {}),
  });
  return wireUnlockTree(rawTree, handleTreeEvent, {
    treeId,
    canUnlock,
    unlockCaption: unlockCaptionFor(selectedNode, opts.unlockLabel),
    currencyAccents,
    costAccents,
  });
}

function paletteStrip(id: string, palette: Record<string, string> | undefined): UiNode | null {
  if (!palette) return null;
  const chips: UiNode[] = [];
  for (const dept of PALETTE_DEPT_ORDER) {
    const hex = paletteHex(palette, dept);
    const labelKey = PALETTE_DEPT_KEYS[dept];
    if (!hex || !labelKey) continue;
    chips.push(
      row(`${id}/palette/${dept}`, [text(`${id}/palette/${dept}/label`, S.tfs(labelKey), ["chip-key"])], {
        cls: ["chip"],
        // theme-lint: allow
        style: { borderLeft: accentBorder(hex, 4) },
      }),
    );
  }
  return chips.length
    ? Stack(`${id}/palette`, chips, { dir: "row", gap: 4, wrap: true, align: "center" })
    : null;
}

/** Build the research console toolbar and height-chained body (no outer vertical `Scroll`). */
export function researchConsoleParts(
  id: string,
  doc: PanelDocument,
  state: ResearchConsoleState,
  active: boolean,
  extensions?: ResearchConsoleExtensions,
): ResearchConsoleParts {
  const powered = state.powered !== false;
  const connected = powered && state.connected === true;
  const statusTone: Tone = connected ? "on" : "off";
  const statusText = labelOrEmpty(state.status) || S.tfs(
    !powered
      ? "research.console.status_unpowered"
      : connected
        ? "research.console.status_online"
        : "research.console.status_offline",
  );
  const refreshLabel = labelOrEmpty(state.labels?.refresh) || S.tfs("research.console.refresh");
  const unlockLabel = labelOrEmpty(state.labels?.unlock) || S.tfs("research.console.unlock");
  const refusalText = labelOrEmpty(state.refusal_label)
    || (typeof state.refusal === "string" && (state.refusal.includes(":") || state.refusal.includes("."))
      ? resolveCatalogKey(state.refusal)
      : "");

  const viewMode = state.view_mode === "ai_inspector" ? "ai_inspector" : "station";
  const isAiInspector = viewMode === "ai_inspector";
  const aiPresent = state.ai_present === true;
  const aiMac = typeof state.ai_mac === "string" ? state.ai_mac.trim() : "";

  const coreName = typeof state.core_name === "string" ? state.core_name.trim() : "";
  const coreMac = typeof state.core_mac === "string" ? state.core_mac.trim() : "";
  const coreMeta = connected && (coreName || coreMac)
    ? Stack(`${id}/core`, some(
        text(`${id}/core/label`, S.tfs("research.console.core_label"), ["doc-heading-meta"]),
        coreName ? text(`${id}/core/name`, coreName, ["list-value"]) : null,
        coreMac ? text(`${id}/core/mac`, coreMac, ["doc-heading-meta"]) : null,
      ), { dir: "row", gap: 6, align: "center" })
    : null;

  const canSwitchStation = active && state.can_unlock === true;
  const canSwitchAi = active && state.can_unlock === true && aiPresent;
  const viewModeControls = Stack(`${id}/view-mode`, [
    press(
      `${id}/view-mode/station`,
      S.tfs("research.console.view_station"),
      scriptAction(doc, "view_mode", "station"),
      {
        variant: !isAiInspector ? "selected" : "default",
        disabled: !canSwitchStation,
      },
    ),
    press(
      `${id}/view-mode/ai_inspector`,
      S.tfs("research.console.view_ai"),
      scriptAction(doc, "view_mode", "ai_inspector"),
      {
        variant: isAiInspector ? "selected" : "default",
        disabled: !canSwitchAi,
      },
    ),
  ], { dir: "row", gap: 4, align: "center" });

  const diskLoaded = connected && state.can_unlock === true && state.disk_loaded === true;
  const toolbar: UiNode[] = some(
    text(`${id}/connection`, statusText, ["doc-heading-state", `tone-${statusTone}`]),
    coreMeta,
    isAiInspector && aiPresent && aiMac ? text(`${id}/ai-mac`, aiMac, ["doc-heading-meta", "mono"]) : null,
    viewModeControls,
    ...(extensions?.toolbarExtra ?? []),
    diskLoaded
      ? press(`${id}/disk-save`, S.tfs("research.disk.action_save"), scriptAction(doc, "disk_save", ""), {
          variant: "default",
          disabled: !active,
        })
      : null,
    diskLoaded
      ? press(`${id}/disk-load`, S.tfs("research.disk.action_load"), scriptAction(doc, "disk_load", ""), {
          variant: "default",
          disabled: !active,
        })
      : null,
    press(`${id}/refresh`, refreshLabel, scriptAction(doc, "refresh", ""), {
      variant: "ghost",
      cls: ["at-end"],
      disabled: !active,
    }),
  );

  const body: UiNode[] = [];
  if (!state.can_unlock) {
    body.push(Notice(`${id}/read-only`, S.tfs("research.console.read_only"), { tone: "idle" }));
  }
  if (isAiInspector) {
    body.push(
      Notice(
        `${id}/ai-inspector-notice`,
        S.tfs(aiPresent ? "research.console.ai_inspector_notice" : "research.console.ai_unavailable"),
        { tone: aiPresent ? "idle" : "off" },
      ),
    );
  }
  if (refusalText) {
    body.push(Notice(`${id}/refusal-notice`, refusalText, { tone: "off" }));
  }

  const feed = isAiInspector && !aiPresent ? undefined : unlockFeedFromDocument(doc);
  if (feed) {
    const treeId = `${id}/tree`;
    const stateKey = isAiInspector ? `${id}/ai` : id;
    const localState = treeStateByDoc.get(stateKey) ?? {};
    const canUnlock = !isAiInspector && active && state.can_unlock === true && connected;
    body.push(buildWiredUnlockTree({
      treeId,
      feed,
      state: localState,
      getState: () => treeStateByDoc.get(stateKey) ?? localState,
      canUnlock,
      unlockLabel,
      emptyPrompt: S.tfs(isAiInspector ? "research.ai.empty" : "ui.document.empty"),
      ...(extensions?.detailWidth !== undefined ? { detailWidth: extensions.detailWidth } : {}),
      palette: isAiInspector ? undefined : state.palette,
      onStatePatch: (patch) => {
        treeStateByDoc.set(stateKey, { ...(treeStateByDoc.get(stateKey) ?? {}), ...patch });
      },
      onUnlock: (nodeId) => scriptAction(doc, "unlock", nodeId),
    }));
  } else if (!isAiInspector) {
    body.push(Notice(`${id}/offline`, statusText, { tone: statusTone }));
    const legend = paletteStrip(id, state.palette);
    if (legend) body.push(legend);
  } else if (aiPresent) {
    body.push(Notice(`${id}/ai-empty`, S.tfs("research.ai.empty"), { tone: "idle" }));
  }

  if (extensions?.bodyExtra?.length) body.push(...extensions.bodyExtra);
  return { toolbar, body };
}

function queueStatusTone(req: ResearchQueueEntry): Tone {
  if (req.status === "unlocked") return "on";
  if (req.status === "refused" || req.status === "closed") return "off";
  if (req.approved === true) return "on";
  return "idle";
}

function queueMissingText(req: ResearchQueueEntry): string {
  if (Array.isArray(req.missing_labels) && req.missing_labels.length > 0) {
    const names = req.missing_labels.map((item) => labelOrEmpty(item)).filter((name) => name.length > 0);
    if (names.length > 0) return names.join(", ");
  }
  if (Array.isArray(req.missing) && req.missing.length > 0) {
    return req.missing
      .map((nodeId) => resolveCatalogKey(`research.node.${nodeId}.name`))
      .filter((name) => name.length > 0)
      .join(", ");
  }
  return "";
}

function queueRowNode(
  id: string,
  doc: PanelDocument,
  state: ResearchConsoleState,
  req: ResearchQueueEntry,
  canManage: boolean,
  active: boolean,
): UiNode {
  const rowId = `${id}/queue/item/${req.id}`;
  const hex = (typeof req.dept_hex === "string" ? color(req.dept_hex) : undefined)
    ?? paletteHex(state.palette, req.dept);
  const nodeLabel = labelOrEmpty(req.node_label) || resolveCatalogKey(`research.node.${req.node}.name`);
  const deptLabel = labelOrEmpty(req.dept_label)
    || S.tfs(PALETTE_DEPT_KEYS[req.dept] ?? "research.dept.general");
  const statusLabel = labelOrEmpty(req.status_label)
    || S.tfs(`research.queue.status.${req.status}`);
  const missingSummary = req.status === "waiting" ? queueMissingText(req) : "";
  const reasonText = labelOrEmpty(req.reason_label)
    || (typeof req.reason === "string" ? req.reason.trim() : "");
  const isActive = req.status === "pending" || req.status === "waiting";
  const canUp = isActive && typeof req.active_index === "number" && req.active_index > 1;
  const canDown = isActive
    && typeof req.active_index === "number"
    && typeof req.active_count === "number"
    && req.active_index < req.active_count;
  const refuseBox = `${rowId}/refuse/reason`;

  const deptChip = hex
    ? text(
        `${rowId}/dept`,
        deptLabel,
        ["chip", "chip-key"],
        // theme-lint: allow
        { borderLeft: accentBorder(hex, 3) },
      )
    : text(`${rowId}/dept`, deptLabel, ["chip", "chip-key"]);

  const head = row(`${rowId}/head`, some(
    text(`${rowId}/node`, nodeLabel, ["grow", "list-value"]),
    deptChip,
    text(`${rowId}/status`, statusLabel, ["chip", `tone-${queueStatusTone(req)}`]),
    req.approved === true
      ? text(`${rowId}/approved`, S.tfs("research.queue.approved_badge"), ["chip", "tone-on"])
      : null,
  ), { cls: ["list-row"] });

  const controls = isActive && canManage
    ? row(`${rowId}/controls`, [
        IconButton(`${rowId}/up`, "\u2191", S.tfs("research.queue.move_up"), {
          event: bind(`${rowId}/up`, scriptAction(doc, "queue_reorder", `${req.id}:up`)),
          disabled: !active || !canUp,
        }),
        IconButton(`${rowId}/down`, "\u2193", S.tfs("research.queue.move_down"), {
          event: bind(`${rowId}/down`, scriptAction(doc, "queue_reorder", `${req.id}:down`)),
          disabled: !active || !canDown,
        }),
        press(`${rowId}/approve`, S.tfs("research.queue.approve"), scriptAction(doc, "queue_approve", String(req.id)), {
          variant: "primary",
          disabled: !active || (req.approved === true && req.active_index === 1),
        }),
        entry(refuseBox, "", () => undefined, {
          submitOnly: true,
          clearOnSubmit: true,
          disabled: !active,
          label: S.tfs("research.queue.refuse_placeholder"),
        }),
        press(
          `${rowId}/refuse`,
          S.tfs("research.queue.refuse"),
          (e) => scriptAction(doc, "queue_refuse", `${req.id}:${capped(e.value ?? "", MAX_REFUSE_REASON_BYTES)}`),
          { submit: refuseBox, variant: "danger", disabled: !active },
        ),
      ], { cls: ["list-row"] })
    : null;

  const children = some(
    head,
    text(`${rowId}/requester`, S.tfs("research.queue.requested_by", { requester: req.requester }), ["hint"]),
    missingSummary
      ? text(`${rowId}/missing`, S.tfs("research.queue.missing_prereqs", { missing: missingSummary }), ["hint"])
      : null,
    reasonText && !(missingSummary && req.reason === `${TFS_PREFIX}research.queue.reason.missing_requirement`)
      ? text(`${rowId}/reason`, reasonText, ["hint"])
      : null,
    controls,
  );

  if (hex) {
    return column(rowId, children, {
      cls: ["card"],
      // theme-lint: allow
      style: { borderLeft: accentBorder(hex, 4) },
    });
  }
  return column(rowId, children, { cls: ["card"] });
}

/** Compact request queue section for `ResearchConsoleExtensions.bodyExtra`. */
export function researchQueueSection(
  id: string,
  doc: PanelDocument,
  state: ResearchConsoleState,
  active: boolean,
): UiNode | null {
  if (state.powered === false || state.connected !== true || state.view_mode === "ai_inspector") {
    return null;
  }
  const feed = unlockFeedFromDocument(doc);
  const selectedNode = feed ? resolveSelectedNode(feed, treeStateByDoc.get(id)?.selected) : undefined;
  const targetNodeId = selectedNode?.v === "full" ? selectedNode.id : undefined;
  const targetNodeLabel = (selectedNode?.l ? resolveResearchFeedText(selectedNode.l) : "")
    || S.tfs("research.queue.select_node");

  const requestableDepts = (Array.isArray(state.requestable_depts) ? state.requestable_depts : [])
    .filter((dept): dept is string => typeof dept === "string" && Object.prototype.hasOwnProperty.call(PALETTE_DEPT_KEYS, dept));
  const defaultDept = requestableDepts.find((dept) => dept !== "general") ?? requestableDepts[0];
  const savedDept = selectedDeptByDoc.get(id);
  const activeDept = savedDept && requestableDepts.includes(savedDept) ? savedDept : defaultDept;

  const deptSelectId = `${id}/queue/dept`;
  const canFile = active
    && !!activeDept
    && !!targetNodeId
    && selectedNode?.s !== "unlocked"
    && selectedNode?.s !== "excluded";
  const composer = activeDept
    ? row(`${id}/queue/composer`, [
        select(
          deptSelectId,
          activeDept,
          requestableDepts.map((dept): Choice => ({
            value: dept,
            text: S.tfs(PALETTE_DEPT_KEYS[dept] ?? "research.dept.general"),
          })),
          (val) => {
            if (requestableDepts.includes(val)) selectedDeptByDoc.set(id, val);
            return undefined;
          },
          { label: S.tfs("research.queue.dept_label"), disabled: !active },
        ),
        text(`${id}/queue/target`, targetNodeLabel, ["grow", "list-label"]),
        press(
          `${id}/queue/request`,
          S.tfs("research.queue.request"),
          (e) => {
            const picked = e.values?.dept?.value;
            const dept = typeof picked === "string" && requestableDepts.includes(picked)
              ? picked
              : activeDept;
            return targetNodeId ? scriptAction(doc, "request", `${dept}:${targetNodeId}`) : undefined;
          },
          {
            variant: "primary",
            disabled: !canFile,
            submitValues: { dept: deptSelectId },
          },
        ),
      ], { cls: ["list-row"] })
    : null;

  const canManage = state.can_manage_queue === true;
  const entries = Array.isArray(state.queue) ? state.queue : [];
  const rows = entries.map((req) => queueRowNode(id, doc, state, req, canManage, active));

  return Section(`${id}/queue`, S.tfs("research.queue.title"), some(
    text(
      `${id}/queue/mode`,
      S.tfs(state.rd_present ? "research.queue.rd_mode" : "research.queue.auto_mode"),
      ["hint"],
    ),
    composer,
    rows.length > 0
      ? Scroll(`${id}/queue/list`, rows, { style: { maxHeight: 150 } })
      : text(`${id}/queue/empty`, S.tfs("research.queue.empty"), ["hint"]),
  ));
}
