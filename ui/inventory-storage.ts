// Disclosed seat names and row positions are the only source of inventory
// addresses. Open windows retain their named item site across receipts.
import type { Json, UiEvent, UiNode } from "@lunatic/ui";
import { hudSlot } from "./slots";
import type {
  GameplayView, InventoryState, InventoryStoreSeat, ItemSite, ItemView,
  SeatAt, SeatOwner, SeatPathStep, SeatPoint,
} from "./model";
import { fromEvent } from "./gesture";
import { MAIN_HUD_SCOPE, hudCache, act, id as scopeId, itemId, itemToken, type HudScope } from "./hud-scope";
import { bind, column, inspect, press, row, screen, some, text, type Command, type Box } from "./view";
import * as S from "./strings";

interface Route { root: string; path: number[] }
interface Container { site: ItemSite; route: Route }
interface BodySeat { kind: "graspers" | "worn"; index: number }
interface StorageContents {
  items: ItemView[];
  label: string;
  sprite?: string;
  cap?: number;
  store?: InventoryStoreSeat;
}

export interface InventoryPresentation {
  readonly current: InventoryState;
  readonly scope: HudScope;
}

export function presentInventory(current: InventoryState, scope: HudScope): InventoryPresentation {
  return { current: { ...current }, scope };
}

export const HUD_CONTROLS_ANCHOR = "hud-origin";

const openedByScope = hudCache<Container[]>();

function getOpened(scopeKey: string): Container[] {
  return openedByScope.get(scopeKey) ?? [];
}

function setOpened(scopeKey: string, next: Container[]): void {
  if (next.length) openedByScope.set(scopeKey, next);
  else openedByScope.delete(scopeKey);
}

export function bodySeatSite(
  current: InventoryState, kind: BodySeat["kind"], index: number, at: SeatAt,
): ItemSite | undefined {
  const seat = current.seats?.[kind]?.[index];
  return seat === undefined
    ? undefined
    : { Seat: { owner: { root: "Body", path: [] }, seat, at } };
}

function pointEqual(left: SeatPoint, right: SeatPoint): boolean {
  if ("Index" in left) return "Index" in right && left.Index === right.Index;
  return "Cell" in right && left.Cell.x === right.Cell.x && left.Cell.y === right.Cell.y;
}

function pointIndex(rows: SeatPoint[], point: SeatPoint): number | undefined {
  const index = rows.findIndex((row) => pointEqual(row, point));
  return index < 0 ? undefined : index;
}

function sameRoot(left: SeatOwner["root"], right: SeatOwner["root"]): boolean {
  if (left === "Body" || right === "Body") return left === "Body" && right === "Body";
  return left.Ground.target === right.Ground.target
    && left.Ground.pos.x === right.Ground.pos.x
    && left.Ground.pos.y === right.Ground.pos.y;
}

function sameOwner(left: SeatOwner, right: SeatOwner): boolean {
  return sameRoot(left.root, right.root)
    && left.path.length === right.path.length
    && left.path.every((step, index) => step.seat === right.path[index].seat
      && pointEqual(step.at, right.path[index].at));
}

function appendOwner(owner: SeatOwner, step: SeatPathStep): SeatOwner {
  return { root: owner.root, path: [...owner.path, step] };
}

function storeForOwner(
  current: InventoryState, owner: SeatOwner, seat?: string,
): InventoryStoreSeat | undefined {
  return current.seats?.stores?.find((store) => sameOwner(store.owner, owner)
    && (seat === undefined || store.seat === seat));
}

function exactPoint(at: SeatAt): at is SeatPoint {
  return typeof at !== "string";
}

function bodySeat(current: InventoryState, seat: string, at: SeatPoint): BodySeat | undefined {
  if (!("Index" in at) || at.Index !== 0) return undefined;
  const grasper = current.seats?.graspers?.indexOf(seat) ?? -1;
  if (grasper >= 0) return { kind: "graspers", index: grasper };
  const worn = current.seats?.worn?.indexOf(seat) ?? -1;
  return worn >= 0 ? { kind: "worn", index: worn } : undefined;
}

function groundOwner(site: Extract<ItemSite, { Ground: unknown }>): SeatOwner {
  return { root: { Ground: site.Ground }, path: [] };
}

function ownerOfSite(site: ItemSite): SeatOwner | undefined {
  if (typeof site === "string") return undefined;
  if ("Ground" in site) return groundOwner(site);
  if (!exactPoint(site.Seat.at)) return undefined;
  return appendOwner(site.Seat.owner, { seat: site.Seat.seat, at: site.Seat.at });
}

function routeForSite(
  current: InventoryState, site: ItemSite, rootHint?: string,
): Route | undefined {
  if (typeof site === "string") return undefined;
  if ("Ground" in site) {
    const root = `ground/${site.Ground.target}`;
    return rootHint === undefined || rootHint === root ? { root, path: [] } : undefined;
  }

  const { owner, seat, at } = site.Seat;
  if (!exactPoint(at)) return undefined;
  let root: string;
  const path: number[] = [];
  if (owner.root === "Body") {
    if (owner.path.length === 0) {
      const role = bodySeat(current, seat, at);
      if (!role) return undefined;
      root = rootHint ?? (role.kind === "graspers" ? `hand/${role.index}` : "");
      if (!root || (role.kind === "graspers" && root !== `hand/${role.index}`)) return undefined;
      return { root, path };
    }
    const [first, ...nested] = owner.path;
    const role = bodySeat(current, first.seat, first.at);
    if (!role) return undefined;
    root = rootHint ?? (role.kind === "graspers" ? `hand/${role.index}` : "");
    if (!root || (role.kind === "graspers" && root !== `hand/${role.index}`)) return undefined;
    let currentOwner: SeatOwner = { root: "Body", path: [first] };
    for (const step of [...nested, { seat, at }]) {
      const store = storeForOwner(current, currentOwner, step.seat);
      const index = store && pointIndex(store.rows, step.at);
      if (index === undefined) return undefined;
      path.push(index);
      currentOwner = appendOwner(currentOwner, step);
    }
  } else {
    const ground = owner.root.Ground;
    root = `ground/${ground.target}`;
    if (rootHint !== undefined && rootHint !== root) return undefined;
    let currentOwner: SeatOwner = { root: owner.root, path: [] };
    for (const step of [...owner.path, { seat, at }]) {
      const store = storeForOwner(current, currentOwner, step.seat);
      const index = store && pointIndex(store.rows, step.at);
      if (index === undefined) return undefined;
      path.push(index);
      currentOwner = appendOwner(currentOwner, step);
    }
  }
  return { root, path };
}

function routeKey(route: Route): string {
  return `${route.root}/${route.path.join("-")}`;
}

function bodyItemAndContents(
  view: GameplayView, current: InventoryState, site: Extract<ItemSite, { Seat: unknown }>,
): { item: ItemView | null | undefined; contents: ItemView[] | null | undefined; label: string } | undefined {
  if (site.Seat.owner.root !== "Body" || site.Seat.owner.path.length) return undefined;
  if (!exactPoint(site.Seat.at)) return undefined;
  const role = bodySeat(current, site.Seat.seat, site.Seat.at);
  if (!role) return undefined;
  if (role.kind === "graspers") {
    return {
      item: current.hands?.[role.index],
      contents: current.held?.[role.index],
      label: S.hand(role.index),
    };
  }
  const worn = current.equipment?.find((entry) => entry.slot === role.index);
  const equipment = view.state.equipment?.slots?.[role.index];
  return {
    item: worn?.item,
    contents: worn?.contents,
    label: equipment?.label ?? S.STORAGE,
  };
}

function groundEntry(
  current: InventoryState, root: Extract<SeatOwner["root"], { Ground: unknown }>,
) {
  return current.open_ground?.find((row) => row.target === root.Ground.target
    && row.pos.x === root.Ground.pos.x && row.pos.y === root.Ground.pos.y);
}

function itemAtSite(view: GameplayView, current: InventoryState, site: ItemSite): ItemView | null | undefined {
  if (typeof site === "string") return undefined;
  if ("Ground" in site) return groundEntry(current, { Ground: site.Ground })?.item;
  const directBody = bodyItemAndContents(view, current, site);
  if (directBody) return directBody.item;
  if (!exactPoint(site.Seat.at)) return undefined;
  const store = storeForOwner(current, site.Seat.owner, site.Seat.seat);
  const index = store && pointIndex(store.rows, site.Seat.at);
  if (index === undefined) return undefined;
  const items = contentsForOwner(view, current, site.Seat.owner);
  return items?.[index];
}

function itemForOwner(view: GameplayView, current: InventoryState, owner: SeatOwner): ItemView | null | undefined {
  if (owner.path.length === 0) {
    return owner.root === "Body" ? undefined : groundEntry(current, owner.root)?.item;
  }
  const last = owner.path[owner.path.length - 1];
  const parent: SeatOwner = { root: owner.root, path: owner.path.slice(0, -1) };
  return itemAtSite(view, current, { Seat: { owner: parent, seat: last.seat, at: last.at } });
}

function contentsForOwner(
  view: GameplayView, current: InventoryState, owner: SeatOwner,
): ItemView[] | null | undefined {
  if (owner.path.length === 0) {
    return owner.root === "Body" ? undefined : groundEntry(current, owner.root)?.contents;
  }
  if (owner.root === "Body" && owner.path.length === 1) {
    const last = owner.path[0];
    const direct = bodyItemAndContents(view, current, {
      Seat: { owner: { root: "Body", path: [] }, seat: last.seat, at: last.at },
    });
    if (direct) return direct.contents ?? direct.item?.contents;
  }
  const item = itemForOwner(view, current, owner);
  return item?.contents;
}

function capacityOf(item: ItemView | null | undefined): number | undefined {
  const declared = (item as { capacity?: unknown } | null | undefined)?.capacity;
  return typeof declared === "number" && declared > 0 ? declared : undefined;
}

function contents(view: GameplayView, current: InventoryState, which: Container): StorageContents | undefined {
  const owner = ownerOfSite(which.site);
  if (!owner) return undefined;
  const body = typeof which.site === "string" || !("Seat" in which.site)
    ? undefined
    : bodyItemAndContents(view, current, which.site);
  const item = body ? body.item : itemAtSite(view, current, which.site);
  const items = body
    ? body.contents ?? body.item?.contents
    : contentsForOwner(view, current, owner);
  if (!items) return undefined;
  const label = body?.label ?? item?.name ?? S.STORAGE;
  const sprite = item?.sprite || undefined;
  const cap = capacityOf(item);
  return {
    items,
    label,
    ...(sprite === undefined ? {} : { sprite }),
    ...(cap === undefined ? {} : { cap }),
    store: storeForOwner(current, owner),
  };
}

function openStorage(which: Container, scopeKey: string): void {
  let list = getOpened(scopeKey);
  if (which.route.path.length >= 4 || list.some((held) => sameSite(held.site, which.site))) return;
  if (list.length >= 8) list = list.slice(1);
  setOpened(scopeKey, [...list, which]);
}

function sameSite(left: ItemSite, right: ItemSite): boolean {
  if (typeof left === "string" || typeof right === "string") return left === right;
  if ("Ground" in left || "Ground" in right) {
    return "Ground" in left && "Ground" in right
      && left.Ground.target === right.Ground.target
      && left.Ground.pos.x === right.Ground.pos.x
      && left.Ground.pos.y === right.Ground.pos.y;
  }
  const leftOwner = ownerOfSite(left);
  const rightOwner = ownerOfSite(right);
  return leftOwner !== undefined && rightOwner !== undefined
    && sameOwner(leftOwner, rightOwner);
}

export function openStorageSite(
  target: ItemSite | undefined, presentation: InventoryPresentation, rootHint?: string,
): Command | undefined {
  if (!target) return undefined;
  const { current, scope } = presentation;
  const route = routeForSite(current, target, rootHint);
  if (!route) return undefined;
  openStorage({ site: target, route }, scope.scopeKey);
  return { kind: "open_storage", target, receipt: current.receipt };
}

export const closeStorage = (scope: HudScope = MAIN_HUD_SCOPE): void => {
  openedByScope.delete(scope.scopeKey);
};

function inventoryTarget(target: ItemSite, receipt: number): Json {
  return { Inventory: { site: target, receipt } };
}

export function inventoryEvent(
  event: UiEvent, target: ItemSite | undefined, item: ItemView | null | undefined,
  presentation: InventoryPresentation, navigate: () => Command | undefined,
  activeSlot = false, rootHint?: string,
): Command | undefined {
  const { current, scope } = presentation;
  if (event.meta) return undefined;
  const shape = fromEvent(event);
  const container = item?.contents != null;
  if (shape?.id === "alt_primary" && container)
    return openStorageSite(target, presentation, rootHint);
  if (target && shape && (((item?.gestures ?? 0) >>> shape.rank) & 1) === 1)
    return { kind: "use_item", target, gesture: shape.id, receipt: current.receipt };
  if (event.type === "context" || (event.type === "activate" && event.shift))
    return target ? inspect(inventoryTarget(target, current.receipt)) : undefined;
  if (event.type !== "activate" || event.shift || event.ctrl || event.alt)
    return undefined;
  if (target && item && current.hands?.[current.active] && !activeSlot)
    return { kind: "interact_item", target, receipt: current.receipt };
  return navigate();
}

export function inventoryEventHandler(
  target: ItemSite | undefined, item: ItemView | null | undefined, presentation: InventoryPresentation,
  navigate: () => Command | undefined, activeSlot = false, rootHint?: string,
): (event: UiEvent) => Command | undefined {
  return (event) => inventoryEvent(event, target, item, presentation, navigate, activeSlot, rootHint);
}

function close(which: Container, scopeKey: string): void {
  const closedOwner = ownerOfSite(which.site);
  if (!closedOwner) return;
  const next = getOpened(scopeKey).filter((held) => {
    const owner = ownerOfSite(held.site);
    return !owner || !sameRoot(owner.root, closedOwner.root)
      || owner.path.length < closedOwner.path.length
      || !closedOwner.path.every((step, index) => {
        const candidate = owner.path[index];
        return candidate !== undefined && candidate.seat === step.seat && pointEqual(candidate.at, step.at);
      });
  });
  setOpened(scopeKey, next);
}

function siteAt(
  which: Container, disclosed: StorageContents, index: number,
): ItemSite | undefined {
  const owner = ownerOfSite(which.site);
  const point = disclosed.store?.rows[index];
  if (!owner || !disclosed.store || !point) return undefined;
  return { Seat: { owner, seat: disclosed.store.seat, at: point } };
}

function activeHandSite(current: InventoryState, at: SeatAt): ItemSite | undefined {
  return bodySeatSite(current, "graspers", current.active, at);
}

function bodyRootContainer(which: Container): boolean {
  return typeof which.site !== "string" && "Seat" in which.site
    && which.site.Seat.owner.root === "Body" && which.site.Seat.owner.path.length === 0;
}

function wornRootIndex(current: InventoryState, which: Container): number | undefined {
  if (typeof which.site === "string" || !("Seat" in which.site)
      || which.site.Seat.owner.root !== "Body" || which.site.Seat.owner.path.length) return undefined;
  if (!exactPoint(which.site.Seat.at)) return undefined;
  const role = bodySeat(current, which.site.Seat.seat, which.site.Seat.at);
  return role?.kind === "worn" ? role.index : undefined;
}

function tokenFor(route: Route): string {
  const key = routeKey(route);
  const hand = route.root.match(/^hand\/(\d+)$/);
  if (hand) return `nested-held/${hand[1]}/${route.path.join("/")}`;
  const ground = route.root.match(/^ground\/(\d+)$/);
  if (ground) return `nested-ground/${ground[1]}/${route.path.join("/")}`;
  const equipment = route.root.match(/^equipment\/(.+)$/);
  if (equipment) return `nested-equipment/${equipment[1]}/${route.path.join("/")}`;
  return key;
}

export function storedSlotHandler(
  target: ItemSite | undefined, item: ItemView, root: string, presentation: InventoryPresentation,
): (event: UiEvent) => Command | undefined {
  const { current } = presentation;
  const hand = activeHandSite(current, { Index: 0 });
  return inventoryEventHandler(target, item, presentation, () => {
    if (item.contents) return openStorageSite(target, presentation, root);
    if (!target || !hand) return undefined;
    return { kind: "move_item", from: target, to: hand, receipt: current.receipt };
  }, false, root);
}

function storedSlot(
  index: number, item: ItemView, container: Container, disclosed: StorageContents,
  presentation: InventoryPresentation,
): UiNode {
  const { current, scope } = presentation;
  const path = [...container.route.path, index];
  const route = { root: container.route.root, path };
  const target = siteAt(container, disclosed, index);
  const id = itemId(scope, current.receipt, `stored/${routeKey(route)}/take`);
  return hudSlot(id, {
    sprite: item.sprite,
    label: S.short(item.name),
    ...(item.fill ? { fill: item.fill } : {}),
    item: itemToken(scope, current.receipt, tokenFor(route)),
    event: bind(id, act(scope, storedSlotHandler(target, item, container.route.root, presentation))),
  });
}

function isGround(site: ItemSite): site is Extract<ItemSite, { Ground: unknown }> {
  return typeof site !== "string" && "Ground" in site;
}

export function storageRegion(
  view: GameplayView,
  place: Box = {},
  presentation: InventoryPresentation,
): UiNode | null {
  const { current, scope } = presentation;
  if (!view.body) { closeStorage(scope); return null; }

  const refreshed: Container[] = [];
  const before = getOpened(scope.scopeKey);
  const refreshedContents = before.length ? new Map<Container, StorageContents>() : undefined;
  for (const container of before) {
    const route = routeForSite(current, container.site, container.route.root);
    if (!route) continue;
    const next = { site: container.site, route };
    const disclosed = contents(view, current, next);
    if (!disclosed) continue;
    refreshed.push(next);
    refreshedContents?.set(next, disclosed);
  }
  setOpened(scope.scopeKey, refreshed);

  for (const ground of current.open_ground ?? []) {
    const site: ItemSite = { Ground: { target: ground.target, pos: ground.pos } };
    const route = routeForSite(current, site);
    if (route && !getOpened(scope.scopeKey).some((which) => sameSite(which.site, site))) {
      openStorage({ site, route }, scope.scopeKey);
    }
  }

  const panels = getOpened(scope.scopeKey).flatMap((which) => {
    const disclosed = refreshedContents?.get(which) ?? contents(view, current, which);
    if (!disclosed) return [];
    const path = `storage/${routeKey(which.route)}`;
    const id = itemId(scope, null, path);
    const actionId = itemId(scope, current.receipt, path);
    const destination = which.site;
    const storeTarget = disclosed.store
      ? { Seat: { owner: ownerOfSite(which.site)!, seat: disclosed.store.seat, at: "FirstFit" as const } }
      : undefined;
    const activeHand = activeHandSite(current, { Index: 0 });
    const takeSource = which.site;
    const canTake = isGround(which.site) || !bodyRootContainer(which);
    const wornIndex = wornRootIndex(current, which);
    const wornSlot = wornIndex === undefined ? undefined : view.state.equipment?.slots?.[wornIndex]?.id;
    const closeReceipt = current.receipt;
    const closeAction = act(scope, () => {
      close(which, scope.scopeKey);
      return { kind: "close_storage", target: destination, receipt: closeReceipt };
    });
    if (!scope.inViewport) bind(`${actionId}/close`, closeAction);
    const body = disclosed.items.length
      ? [row(`${id}/items`, disclosed.items.map((item, index) => storedSlot(index, item, which, disclosed, presentation)), { cls: ["storage-grid"] })]
      : [text(`${id}/empty`, S.tfs("ui.storage.empty"), ["hint"])];
    const actionRow = some(
      press(`${actionId}/store`, S.STORE_HELD,
        act(scope, activeHand && storeTarget
          ? { kind: "move_item", from: activeHand, to: storeTarget, receipt: current.receipt }
          : () => undefined),
        { variant: "ghost" }),
      canTake
        ? press(`${actionId}/take`, S.tfs("ui.storage.take_container"),
            act(scope, activeHand
              ? { kind: "move_item", from: takeSource, to: activeHand, receipt: current.receipt }
              : () => undefined),
            { variant: "ghost" })
        : wornSlot !== undefined
          ? press(`${actionId}/off`, S.TAKE_OFF, act(scope, { kind: "unequip", slot: wornSlot }), { variant: "ghost" })
          : null,
    );
    if (scope.inViewport) {
      const remoteToolbar = some(
        text(`${id}/title`, S.storageTitle(disclosed.label), ["titlebar-title", "grow"]),
        disclosed.cap === undefined
          ? null
          : text(`${id}/fill`, S.storageFill(disclosed.items.length, disclosed.cap), ["storage-count"]),
        press(`${actionId}/close`, S.CLOSE_MARK, closeAction, { variant: "ghost", cls: ["btn-chrome-close"] }),
      );
      return [screen(id, {
        toolbar: remoteToolbar,
        body: [
          row(`${id}/actions`, actionRow, { cls: ["remote-storage-actions"] }),
          ...body,
        ],
      }, {
        cls: ["pane", "storage-window", "remote-storage-pane", ...(place.cls ?? [])],
        style: { width: "100%", maxHeight: 190, ...(place.style ?? {}) },
      })];
    }
    const controls = [
      ...actionRow,
      ...some(disclosed.cap === undefined
        ? null
        : text(`${id}/fill`, S.storageFill(disclosed.items.length, disclosed.cap), ["storage-count"])),
    ];
    return [{
      ...screen(id, { toolbar: controls, body }, { cls: ["pane", "storage-window", ...(place.cls ?? [])], ...(place.style ? { style: place.style } : {}) }),
      window: {
        key: id,
        title: S.storageTitle(disclosed.label),
        ...(disclosed.sprite ? { titleAsset: disclosed.sprite } : {}),
        width: 320,
        height: Math.min(420, 100 + Math.max(1, Math.ceil(disclosed.items.length / 7)) * 48),
        ...(which.route.path.length
          ? {}
          : isGround(which.site)
            ? { source: `ground/${which.site.Ground.target}` }
            : { source: HUD_CONTROLS_ANCHOR, placement: "above" as const }),
        close: `${actionId}/close`,
      },
    }];
  });
  if (!panels.length) return null;
  if (scope.inViewport) {
    return column(scopeId(scope, "storage-windows"), panels, {
      cls: ["hudgroup", "remote-storage-stack"],
      style: { position: "absolute", right: 10, bottom: 148, width: 292, maxHeight: 220 },
    });
  }
  return column(scopeId(scope, "storage-windows"), panels, { cls: ["hudgroup"] });
}
