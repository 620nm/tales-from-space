// Station Research Console (`content/lib/research/console.luau`):
// link status header, core identity readout, department palette accents,
// and an `UnlockTree` wired through `ui/view.ts` `bind()` without nested scroll.
import type {
  Json, StyleValue, Tone, UiEvent, UiLabel, UiNode,
  UnlockFeed, UnlockFeedNode, UnlockFeedText, UnlockTreeState,
} from "@lunatic/ui";
import {
  Notice, Stack, UnlockTree, color, dispatchUnlockTreeEvent,
  sortNodesReadingOrder, unlockFeedFromDocument,
} from "@lunatic/ui";
import { scriptAction } from "../document-action";
import type { DocumentIdentity, PanelDocument, ResearchConsoleState } from "../document-model";
import { isStaleRemoteKey } from "../hud-scope";
import { readoutText } from "../labels";
import * as S from "../strings";
import { bind, press, row, some, text, type Command, type Handler } from "../view";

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
const docKey = (prefix: string, doc: DocumentIdentity): string => `${prefix}/${doc.id}/${doc.generation}`;

/** Retain transient `UnlockTreeState` only for currently open documents. */
export function retainResearchConsoleState(open: readonly PanelDocument[], prefix = "doc"): void {
  const keep = new Set(open.map((doc) => docKey(prefix, doc)));
  const scopePrefix = `${prefix}/`;
  for (const key of treeStateByDoc.keys()) {
    if (key.startsWith(scopePrefix) && !keep.has(key)) treeStateByDoc.delete(key);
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
}

function resolveCatalogKey(key: string): string {
  if (!key) return "";
  if (key.startsWith(TFS_PREFIX)) return S.tfs(key.slice(TFS_PREFIX.length));
  if (key.includes(":") || key.startsWith("engine.")) return S.word(key);
  return S.tfs(key);
}

/** Resolve an `UnlockFeedText` entry using pack-scoped keys when unprefixed. */
export function resolveResearchFeedText(value: UnlockFeedText): string {
  if ("t" in value && typeof value.t === "string") return value.t;
  if ("k" in value && typeof value.k === "string") return resolveCatalogKey(value.k);
  return "";
}

const labelOrEmpty = (value: UiLabel | null | undefined): string =>
  value == null ? "" : readoutText(value as unknown as Json);

function paletteHex(palette: Record<string, string> | undefined, key: string): string | undefined {
  if (!palette || !Object.prototype.hasOwnProperty.call(palette, key)) return undefined;
  const raw = palette[key];
  return typeof raw === "string" ? color(raw) : undefined;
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

  const coreName = typeof state.core_name === "string" ? state.core_name.trim() : "";
  const coreMac = typeof state.core_mac === "string" ? state.core_mac.trim() : "";
  const coreMeta = connected && (coreName || coreMac)
    ? Stack(`${id}/core`, some(
        text(`${id}/core/label`, S.tfs("research.console.core_label"), ["doc-heading-meta"]),
        coreName ? text(`${id}/core/name`, coreName, ["list-value"]) : null,
        coreMac ? text(`${id}/core/mac`, coreMac, ["doc-heading-meta"]) : null,
      ), { dir: "row", gap: 6, align: "center" })
    : null;

  const diskLoaded = connected && state.can_unlock === true && state.disk_loaded === true;
  const toolbar: UiNode[] = some(
    text(`${id}/connection`, statusText, ["doc-heading-state", `tone-${statusTone}`]),
    coreMeta,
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
  if (refusalText) {
    body.push(Notice(`${id}/refusal-notice`, refusalText, { tone: "off" }));
  }

  const feed = unlockFeedFromDocument(doc);
  if (feed) {
    const treeId = `${id}/tree`;
    const localState = treeStateByDoc.get(id) ?? {};
    const canUnlock = active && state.can_unlock === true && connected;
    const updateTreeState = (patch: Partial<UnlockTreeState>): undefined => {
      treeStateByDoc.set(id, { ...(treeStateByDoc.get(id) ?? {}), ...patch });
      return undefined;
    };
    const handleTreeEvent: Handler = (e: UiEvent): Command | undefined =>
      dispatchUnlockTreeEvent<Command>(treeId, e, feed, treeStateByDoc.get(id) ?? localState, {
        onSelect: (displayIndex) => updateTreeState({ selected: displayIndex }),
        onMode: (mode) => updateTreeState({ mode }),
        onZoom: (zoom) => updateTreeState({ zoom }),
        onUnlock: (nodeId) => (canUnlock ? scriptAction(doc, "unlock", nodeId) : undefined),
      });

    const currencyAccents = new Map<string, string>();
    (feed.cur ?? []).forEach((cur, index) => {
      const hex = paletteHexForCurrency(cur.id, state.palette);
      if (hex) currencyAccents.set(`${treeId}/cur/${index}`, hex);
    });
    const selectedNode = resolveSelectedNode(feed, localState.selected);
    const costAccents = new Map<string, string>();
    if (selectedNode?.v === "full" && selectedNode.c?.length) {
      selectedNode.c.forEach((clause, index) => {
        const primary = clause.c[0] !== undefined ? feed.cur?.[clause.c[0]] : undefined;
        const hex = primary ? paletteHexForCurrency(primary.id, state.palette) : undefined;
        if (hex) costAccents.set(`${treeId}/detail/costs/list/${index}`, hex);
      });
    }

    const rawTree = UnlockTree(treeId, {
      feed,
      state: localState,
      event: treeId,
      resolveText: resolveResearchFeedText,
      emptyPrompt: S.tfs("ui.document.empty"),
      ...(extensions?.detailWidth !== undefined ? { detailWidth: extensions.detailWidth } : {}),
    });
    body.push(wireUnlockTree(rawTree, handleTreeEvent, {
      treeId,
      canUnlock,
      unlockCaption: unlockCaptionFor(selectedNode, unlockLabel),
      currencyAccents,
      costAccents,
    }));
  } else {
    body.push(Notice(`${id}/offline`, statusText, { tone: statusTone }));
    const legend = paletteStrip(id, state.palette);
    if (legend) body.push(legend);
  }

  if (extensions?.bodyExtra?.length) body.push(...extensions.bodyExtra);
  return { toolbar, body };
}
