// Research Protolathe (`content/lib/research/protolathe.luau`):
// connected-core status and toolbar, print queue readout with per-item
// and full-queue cancel controls, category filter bar, and available design
// fabrication table. Zero raw English strings; all styling via kit classes.
import type { Json, Tone, UiLabel, UiNode } from "@lunatic/ui";
import { Notice, Section, Stack, Table } from "@lunatic/ui";
import { scriptAction } from "../document-action";
import type {
  DocumentIdentity,
  PanelDocument,
  ProtolatheDesign,
  ProtolatheQueueItem,
  ProtolatheState,
} from "../document-model";
import { isStaleRemoteKey } from "../hud-scope";
import { readoutText } from "../labels";
import * as S from "../strings";
import { column, icon, press, row, some, text } from "../view";

/** Toolbar and scrollable body rendered inside `doc-pane`. */
export interface ProtolatheParts {
  toolbar: UiNode[];
  body: UiNode[];
}

const TFS_PREFIX = "lunatic/tfs:";
const DESIGN_COLUMNS = [32, "1fr", "auto", "auto"] as const;
const QUEUE_COLUMNS = [32, "1fr", "auto", "auto"] as const;
const CATEGORY_ALL = "all";

const CATEGORY_KEYS: Readonly<Record<string, string>> = {
  all: "research.lathe.category.all",
  stock_tier1: "research.lathe.category.stock_tier1",
  stock_tier2: "research.lathe.category.stock_tier2",
  stock_tier3: "research.lathe.category.stock_tier3",
  stock_tier4: "research.lathe.category.stock_tier4",
};

const selectedCategoryByDoc = new Map<string, string>();
const docKey = (prefix: string, doc: DocumentIdentity): string => `${prefix}/${doc.id}/${doc.generation}`;

/** Retain selected category filter only for currently open protolathe documents. */
export function retainProtolatheState(open: readonly PanelDocument[], prefix = "doc"): void {
  const keep = new Set(open.map((doc) => docKey(prefix, doc)));
  const scopePrefix = `${prefix}/`;
  for (const key of selectedCategoryByDoc.keys()) {
    if (key.startsWith(scopePrefix) && !keep.has(key)) selectedCategoryByDoc.delete(key);
  }
}

/** Drop remote protolathe UI state outside `activePrefix` (or all when null). */
export function sweepRemoteProtolatheState(activePrefix: string | null): void {
  const keepPrefix = activePrefix ? `${activePrefix}/` : null;
  for (const key of selectedCategoryByDoc.keys()) {
    if (
      isStaleRemoteKey(key, activePrefix) ||
      (key.startsWith("remote/") && (!keepPrefix || !key.startsWith(keepPrefix)))
    ) {
      selectedCategoryByDoc.delete(key);
    }
  }
}

function resolveCatalogKey(key: string | undefined): string {
  if (!key) return "";
  if (key.startsWith(TFS_PREFIX)) return S.tfs(key.slice(TFS_PREFIX.length));
  if (key.includes(":") || key.startsWith("engine.")) return S.word(key);
  return S.tfs(key);
}

const labelOrEmpty = (value: UiLabel | null | undefined): string =>
  value == null ? "" : readoutText(value as unknown as Json);

function formatDuration(seconds: number | undefined): string {
  const value = typeof seconds === "number" && Number.isFinite(seconds) && seconds > 0 ? seconds : 0;
  const formatted = Number.isInteger(value) ? String(value) : value.toFixed(1);
  return S.tfs("research.lathe.duration_s", { seconds: formatted });
}

function categoryCaption(category: string): string {
  const key = CATEGORY_KEYS[category];
  return key ? S.tfs(key) : S.tfs(`research.lathe.category.${category}`);
}

function queueRow(
  id: string,
  doc: DocumentIdentity,
  item: ProtolatheQueueItem,
  active: boolean,
): UiNode[] {
  const key = `${id}/queue/item/${item.id}`;
  const stateKey = item.active ? "research.lathe.queue_printing" : "research.lathe.queue_queued";
  return [
    icon(`${key}/icon`, item.sprite) ?? text(`${key}/icon`, ""),
    column(`${key}/info`, [
      text(`${key}/name`, resolveCatalogKey(item.label_key), ["pname"]),
      text(`${key}/state`, S.tfs(stateKey), ["hint"]),
    ]),
    text(`${key}/time`, formatDuration(item.print_seconds), ["stock"]),
    press(`${key}/cancel`, S.tfs("research.lathe.cancel"), scriptAction(doc, "cancel", String(item.id)), {
      variant: "default",
      disabled: !active,
    }),
  ];
}

function designRow(
  id: string,
  doc: DocumentIdentity,
  design: ProtolatheDesign,
  canPrint: boolean,
): UiNode[] {
  const key = `${id}/design/${design.id}`;
  return [
    icon(`${key}/icon`, design.sprite) ?? text(`${key}/icon`, ""),
    column(`${key}/info`, [
      text(`${key}/name`, resolveCatalogKey(design.label_key), ["pname"]),
      text(`${key}/category`, categoryCaption(design.category), ["hint"]),
    ]),
    text(`${key}/time`, formatDuration(design.print_seconds), ["stock"]),
    press(`${id}/print/${design.id}`, S.tfs("research.lathe.print"), scriptAction(doc, "print", design.id), {
      variant: "primary",
      disabled: !canPrint,
    }),
  ];
}

/** Build the protolathe toolbar and body for `ui/documents.ts`. */
export function protolatheParts(
  id: string,
  doc: DocumentIdentity,
  state: ProtolatheState,
  active: boolean,
): ProtolatheParts {
  const powered = state.powered !== false;
  const panelOpen = state.panel_open === true;
  const connected = powered && state.connected === true;
  const printing = state.printing === true;
  const queueCap = typeof state.queue_cap === "number" && state.queue_cap > 0 ? state.queue_cap : 8;
  const queue = Array.isArray(state.queue) ? state.queue : [];
  const designs = Array.isArray(state.designs) ? state.designs : [];
  const categories = Array.isArray(state.categories) ? state.categories : [];
  const queueFull = queue.length >= queueCap;

  const statusTone: Tone = !powered || panelOpen
    ? "off"
    : printing || connected
      ? "on"
      : "idle";
  const statusText = labelOrEmpty(state.status) || S.tfs(
    !powered
      ? "research.lathe.status_unpowered"
      : panelOpen
        ? "research.lathe.status_panel_open"
        : printing
          ? "research.lathe.status_printing"
          : connected
            ? "research.lathe.status_online"
            : "research.lathe.status_standalone",
  );

  const coreName = typeof state.core_name === "string" && state.core_name.trim()
    ? state.core_name.trim()
    : S.tfs("entity.research_core.name");
  const coreMac = typeof state.core_mac === "string" ? state.core_mac.trim() : "";
  const coreMeta = connected
    ? Stack(`${id}/core`, some(
        text(`${id}/core/label`, S.tfs("research.lathe.core_label"), ["doc-heading-meta"]),
        text(`${id}/core/name`, coreName, ["list-value"]),
        coreMac ? text(`${id}/core/mac`, coreMac, ["doc-heading-meta"]) : null,
      ), { dir: "row", gap: 6, align: "center" })
    : null;

  const toolbar: UiNode[] = some(
    text(`${id}/status`, statusText, ["doc-heading-state", `tone-${statusTone}`]),
    coreMeta,
    press(`${id}/materials`, S.tfs("ui.vault.materials"), scriptAction(doc, "materials"), {
      cls: ["at-end"],
      disabled: !active,
    }),
    press(`${id}/sync`, S.tfs("research.lathe.sync"), scriptAction(doc, "sync", ""), {
      variant: "ghost",
      disabled: !active || !powered,
    }),
  );

  const noticeText = labelOrEmpty(state.notice_label)
    || (typeof state.notice === "string" && (state.notice.includes(":") || state.notice.includes("."))
      ? resolveCatalogKey(state.notice)
      : "");
  const refusalText = labelOrEmpty(state.refusal_label)
    || (typeof state.refusal === "string" && (state.refusal.includes(":") || state.refusal.includes("."))
      ? resolveCatalogKey(state.refusal)
      : "");

  const body: UiNode[] = [];
  if (noticeText) {
    body.push(Notice(`${id}/notice`, noticeText, { tone: "idle" }));
  }
  if (refusalText) {
    body.push(Notice(`${id}/refusal`, refusalText, { tone: "off" }));
  }
  if (powered && !panelOpen && !connected) {
    body.push(Notice(`${id}/standalone`, S.tfs("research.lathe.standalone_hint"), { tone: "idle" }));
  }

  const queueChildren: UiNode[] = queue.length > 0
    ? [
        Table(
          `${id}/queue/table`,
          [...QUEUE_COLUMNS],
          queue.map((item) => queueRow(id, doc, item, active)),
        ),
        row(`${id}/queue/actions`, [
          press(`${id}/queue/clear`, S.tfs("research.lathe.cancel_all"), scriptAction(doc, "cancel", "all"), {
            variant: "danger",
            cls: ["at-end"],
            disabled: !active,
          }),
        ]),
      ]
    : [text(`${id}/queue/empty`, S.tfs("research.lathe.queue_empty"), ["hint"])];

  body.push(
    Section(
      `${id}/queue`,
      S.tfs("research.lathe.queue_heading", { count: queue.length, cap: queueCap }),
      queueChildren,
    ),
  );

  const savedCategory = selectedCategoryByDoc.get(id) ?? CATEGORY_ALL;
  const activeCategory = savedCategory === CATEGORY_ALL || categories.includes(savedCategory)
    ? savedCategory
    : CATEGORY_ALL;

  const categoryButtons: UiNode[] = [CATEGORY_ALL, ...categories].map((cat) =>
    press(
      `${id}/category/${cat}`,
      categoryCaption(cat),
      () => {
        selectedCategoryByDoc.set(id, cat);
        return undefined;
      },
      {
        variant: activeCategory === cat ? "selected" : "default",
      },
    ),
  );
  body.push(Stack(`${id}/categories`, categoryButtons, { dir: "row", gap: 4, wrap: true }));

  const canPrint = active && powered && !panelOpen && !queueFull;
  const filteredDesigns = activeCategory === CATEGORY_ALL
    ? designs
    : designs.filter((design) => design.category === activeCategory);

  const designChildren: UiNode[] = filteredDesigns.length > 0
    ? [
        Table(
          `${id}/designs/table`,
          [...DESIGN_COLUMNS],
          filteredDesigns.map((design) => designRow(id, doc, design, canPrint)),
        ),
      ]
    : [text(`${id}/designs/empty`, S.tfs("research.lathe.designs_empty"), ["hint"])];

  body.push(Section(`${id}/designs`, S.tfs("research.lathe.designs_heading"), designChildren));

  return { toolbar, body };
}
