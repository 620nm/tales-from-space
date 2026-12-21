// Scope identifiers and action wrappers for rendering the gameplay HUD
// either at the top level or embedded inside an interactive camera viewport.
import type { Action } from "@lunatic/ui";
import { remoteAction } from "@lunatic/ui";
import type { Command, Handler } from "./view";

export interface HudScope {
  readonly scopeKey: string;
  readonly prefix: string;
  readonly inViewport: boolean;
  readonly camera?: string;
  readonly generation: number;
  wrap(action: Command): Command;
}

/** Keyboard bindings whose IDs are also their action kinds. */
export const directShortcuts = new Set([
  "swap", "drop", "use_self", "use_other", "stop_pull", "equip", "throw_mode",
]);

const CAMERA_KEY = /^[a-zA-Z0-9_:/.-]{1,64}$/;

export function isValidCameraKey(value: unknown): value is string {
  return typeof value === "string" && CAMERA_KEY.test(value) && !value.includes("..");
}

export function isCameraGeneration(value: unknown): value is number {
  return typeof value === "number" && Number.isInteger(value) && value > 0 && value <= 0xffffffff;
}

export const MAIN_HUD_SCOPE: HudScope = {
  scopeKey: "main",
  generation: 0,
  prefix: "",
  inViewport: false,
  wrap: (action) => action,
};

// Module-local HUD caches share the same primary and single live remote lifetime.
const hudCaches: Map<string, unknown>[] = [];

export function hudCache<T>(): Map<string, T> {
  const cache = new Map<string, T>();
  hudCaches.push(cache);
  return cache;
}

export function sweepHudCaches(active?: HudScope): void {
  for (const cache of hudCaches) {
    for (const key of cache.keys()) {
      if (key !== MAIN_HUD_SCOPE.scopeKey && key !== active?.scopeKey) cache.delete(key);
    }
  }
}

export function remoteHudScope(camera: string, generation: number): HudScope {
  // GPUI follows a held press by node ID. Keep the generation exact and
  // reserve at least 85 of 128 bytes for HUD paths, even with a long key.
  const prefix = camera.length <= 24
    ? `remote/${generation}/${camera}/`
    : `remote/${generation}:${fnv1a(camera).toString(16)}/`;
  return {
    scopeKey: `remote:${generation}:${camera}`,
    prefix,
    inViewport: true,
    camera,
    generation,
    wrap: (action) => remoteAction(camera, generation, action as unknown as Action) as unknown as Command,
  };
}

export function id(scope: HudScope, name: string): string {
  return scope.prefix ? `${scope.prefix}${name}` : name;
}

/** Controls follow a receipt. A passive container keeps its scroll position. */
export function itemId(scope: HudScope, receipt: number | null, path: string): string {
  if (!scope.inViewport) return path;
  const prefix = receipt === null ? scope.prefix : `${scope.prefix}i${receipt}/`;
  return prefix.length + path.length <= 120
    ? prefix + path
    : `${prefix}route/${fnv1a(path).toString(16)}`;
}

/** Camera keys can contain slashes. An oversized native key leaves the press click-only. */
export function itemToken(scope: HudScope, receipt: number, token: string): string | undefined {
  if (!scope.inViewport) return token;
  if (!isValidCameraKey(scope.camera) || !isCameraGeneration(scope.generation)) return undefined;
  if (!Number.isInteger(receipt) || receipt < 0 || receipt > 0xffffffff) return undefined;
  const key = `remote/${scope.generation}/${receipt}/${scope.camera.length}/${scope.camera}/${token}`;
  return key.length <= 128 ? key : undefined;
}

function fnv1a(input: string): number {
  let hash = 0x811c9dc5;
  for (let index = 0; index < input.length; index += 1) {
    const code = input.charCodeAt(index);
    hash = Math.imul(hash ^ (code & 0xff), 0x01000193) >>> 0;
    if (code > 0xff) {
      hash = Math.imul(hash ^ (code >>> 8), 0x01000193) >>> 0;
    }
  }
  return hash;
}

export const REMOTE_DOCUMENT_ROOT = "r/";

/** Deterministic short document id prefix, bounded well below the 128-byte NodeId cap. */
export function documentPrefix(scope: HudScope): string {
  if (!scope.inViewport || !scope.camera) return "doc";
  // For a fixed camera each generation gets a distinct 32-bit suffix.
  const identity = (fnv1a(scope.camera) ^ scope.generation) >>> 0;
  return `${REMOTE_DOCUMENT_ROOT}${identity.toString(16).padStart(8, "0")}/doc`;
}

/** True when a document-scoped local-state key belongs to an inactive remote camera. */
export function isStaleRemoteKey(key: string, activePrefix: string | null): boolean {
  if (!key.startsWith(REMOTE_DOCUMENT_ROOT)) return false;
  return !activePrefix || !key.startsWith(`${activePrefix}/`);
}

export function act(scope: HudScope, action: Handler): Handler {
  if (!scope.inViewport) return action;
  if (typeof action === "function") {
    return (event, rawView) => {
      const result = action(event, rawView);
      return result ? scope.wrap(result) : undefined;
    };
  }
  return scope.wrap(action);
}
